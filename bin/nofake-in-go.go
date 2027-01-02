
package main

import (
	"bufio"
	"encoding/gob"
	"errors"
	"fmt"
	"io"
	"os"
	"regexp"
	"slices"
	"strconv"
	"strings"
)

const (
	defaultLineFormat = `#line %L "%F"%N`

	// Private Use Area (PUA) placeholders for escaped @<< and
	// @>> (UTF-8: \xee\x82\xab / \xee\x82\xbb)
	escOpen = "\uE0AB"
	escClose = "\uE0BB"
)

var (
	chunkStartRe = regexp.MustCompile(`^<<(.+?)>>=\s*$`)
	chunkRefRe = regexp.MustCompile(`<<(.+?)>>`)
)

// Config holds parsed command-line options
type Config struct {
	Chunks		[]string
	Files		[]string
	LineFormat	string
	Sync		bool
	ListAll		bool
	ListRoots	bool
	NoOp		bool
	StrictErrors	bool
	ShowVersion	bool
	DumpPath	string
	LoadPath	string
}

// ChunkLine represents a single source line belonging to a chunk
type ChunkLine struct {
	File 	string
	Line	int
	Text	string
}

// ChunkMeta tracks metadata and extraction counts
type ChunkMeta struct {
	NChunks		int
	NExtractions	int
	FirstFile	string
	FirstLine	int
}

// SavedState is the gob-serialized representation used by --dump and --load
type SavedState struct {
	Meta	map[string]*ChunkMeta
	Chunks	map[string][]ChunkLine
}

type lineDirective struct {
	File	string
	Line	int
}

type outputItem struct {
	isDirectives	bool
	directives	[]lineDirective
	text		string
}

// NoFake holds parsed noweb chunks and execution configuration
type NoFake struct {
	cfg		Config
	chunks		map[string][]ChunkLine
	meta		map[string]*ChunkMeta
	beingExtracted	map[string]int
	errOut		io.Writer
}

func NewNoFake(cfg Config, errOut io.Writer) *NoFake {
	return &NoFake{
		cfg:			cfg,
		chunks:			make(map[string][]ChunkLine),
		meta:			make(map[string]*ChunkMeta),
		beingExtracted:		make(map[string]int),
		errOut:			errOut,
	}
}

func (n *NoFake) warn(format string, args ...any) error {
	msg := fmt.Sprintf(format, args...)
	if n.cfg.StrictErrors {
		return errors.New(msg)
	}
	fmt.Fprintln(n.errOut, msg)
	return nil
}

func (n *NoFake) formatLineDirective(file string, line int) string {
	r := strings.NewReplacer(
		"%F", file,
		"%L", strconv.Itoa(line),
		"%N", "\n",
	)
	return r.Replace(n.cfg.LineFormat)
}

// ReadFile parses a noweb file, or stdin when name is "-".
func (n *NoFake) ReadFile(name string) error {
	if name == "-" {
		return n.Read("-", os.Stdin)
	}
	f, err := os.Open(name)
	if err != nil {
		return err
	}
	defer f.Close()
	return n.Read(name, f)
}

// Read parses noweb chunks from r, attributing lines to name
func (n *NoFake) Read(name string, r io.Reader) error {
	br := bufio.NewReader(r)
	lineNum := 0
	var currentChunk string
	inChunk := false
	for {
		raw, err := br.ReadString('\n')
		if err != nil && !errors.Is(err, io.EOF) {
			return fmt.Errorf("reading %s: %w", name, err)
		}
		if errors.Is(err, io.EOF) && len(raw) == 0 {
			break
		}
		lineNum++
		line := strings.TrimSuffix(raw, "\n")
		if m := chunkStartRe.FindStringSubmatch(line); m != nil {
			currentChunk = m[1]
			inChunk = true
			meta, ok := n.meta[currentChunk]
			if !ok {
				meta = &ChunkMeta{
					FirstFile: name,
					FirstLine: lineNum,
				}
				n.meta[currentChunk] = meta
			}
			meta.NChunks++
		} else if inChunk {
			if isChunkEnd(line) {
				inChunk = false
				currentChunk = ""
			} else {
				if strings.HasPrefix(line, "@@") {
					line = line[1:]
				}
				n.chunks[currentChunk] = append(n.chunks[currentChunk], ChunkLine{
					File: name,
					Line: lineNum,
					Text: line,
				})
			}
		}
		if errors.Is(err, io.EOF) {
			break
		}
	}
	return nil
}

// LoadState restores previously dumped chunks and metadata
func (n *NoFake) LoadState(path string) error {
	var r io.Reader
	if path == "-" {
		if isTerminal(os.Stdin) {
			return errors.New("Error, will not load binary data from a terminal.")
		}
		r = os.Stdin
	} else {
		f, err := os.Open(path)
		if err != nil {
			if errors.Is(err, os.ErrNotExist) {
				return errors.New("Error, state file does not exist.")
			}
			return err
		}
		defer f.Close()
		r = bufio.NewReader(f)
	}
	var state SavedState
	if err := gob.NewDecoder(r).Decode(&state); err != nil {
		return fmt.Errorf("Error, failed to decode state: %w", err)
	}
	if state.Meta != nil {
		n.meta = state.Meta
	}
	if state.Chunks != nil {
		n.chunks = state.Chunks
	}
	return nil
}

// DumpState serializes current chunks and metadata using encoding/gob
func (n *NoFake) DumpState(path string) error {
	state := SavedState{
		Meta:	n.meta,
		Chunks:	n.chunks,
	}
	if path == "-" {
		if isTerminal(os.Stdout) {
			return errors.New("Error, will not dump binary data to a terminal.")
		}
		return gob.NewEncoder(os.Stdout).Encode(state)
	}
	f, err := os.Create(path)
	if err != nil {
		return err
	}
	bw := bufio.NewWriter(f)
	if err := gob.NewEncoder(bw).Encode(state); err != nil {
		f.Close()
		return err
	}
	if err := bw.Flush(); err != nil {
		f.Close()
		return err
	}
	return f.Close()
}

// Extract recursively expands a named chunk into output lines and
// optional #line directives
func (n *NoFake) Extract(parentFile string, parentLine int, chunk string) ([]outputItem, error) {
	if n.beingExtracted[chunk] > 0 {
		return nil, fmt.Errorf("Error, the chunk <<%s>> is used in it's own definition (at %s:%d)",
			chunk, parentFile, parentLine)
	}
	n.beingExtracted[chunk]++
	defer func() { n.beingExtracted[chunk]-- }()

	n.meta[chunk].NExtractions++

	input := n.chunks[chunk]
	if len(input) == 0 {
		if err := n.warn("Warning, the chunk <<%s>> is empty (at %s:%d).",
			chunk, parentFile, parentLine); err != nil {
			return nil, err
		}
	}

	// prune repeated traversals during --list-roots after scanning
	// this chunk once
	if n.cfg.ListRoots && len(input) > 0 {
		n.chunks[chunk] = []ChunkLine{{
			File: input[0].File,
			Line: input[0].Line,
			Text: "",
		}}
	}

	var res []outputItem

	appendDirectives := func(dirs ...lineDirective) {
		if len(res) > 0 && res[len(res)-1].isDirectives {
			res[len(res)-1].directives = append(res[len(res)-1].directives, dirs...)
		} else {
			copied := make([]lineDirective, len(dirs))
			copy(copied, dirs)
			res = append(res, outputItem{isDirectives: true, directives: copied})
		}
	}

	prevFile := ""
	prevLine := -1

	// loop through chunk lines
	for _, cl := range input {
		if n.cfg.Sync {
			if cl.File != prevFile || cl.Line != prevLine+1 {
				appendDirectives(lineDirective{File: cl.File, Line: cl.Line})
			}
			prevFile = cl.File
			prevLine = cl.Line
		}
		line := cl.Text
		if strings.ContainsRune(line, '@') {
			line = strings.ReplaceAll(line, "@<<", escOpen)
			line = strings.ReplaceAll(line, "@>>", escClose)
		}
		acc := ""
		for {
			loc := chunkRefRe.FindStringSubmatchIndex(line)
			if loc == nil {
				res = append(res, outputItem{text: acc + line})
				break
			}
			before := line[:loc[0]]
			chunkRef := line[loc[2]:loc[3]]
			after := line[loc[1]:]
			prevLine = -1 // signal out of sync
			if _, ok := n.meta[chunkRef]; !ok {
				if err := n.warn("Warning, the chunk <<%s>> does not exist (at %s:%d).",
					chunkRef, cl.File, cl.Line); err != nil {
					return nil, err
				}
				break
			}
			refItems, err := n.Extract(cl.File, cl.Line, chunkRef)
			if err != nil {
				return nil, err
			}
			// propagate leading #line directives before expanding chunk lines
			for len(refItems) > 0 && refItems[0].isDirectives {
				appendDirectives(refItems[0].directives...)
				refItems = refItems[1:]
			}
			if len(refItems) > 1 {
				// include earlier inline expansions in the first line and its indent
				before = acc + before
				acc = ""
				beforeHasContent := !isBlank(before)
				indent := computeIndent(before)
				first := refItems[0]
				middle := refItems[1 : len(refItems)-1]
				last := refItems[len(refItems)-1]
				if beforeHasContent || len(first.text) > 0 {
					res = append(res, outputItem{text: before + first.text})
				} else {
					res = append(res, outputItem{text: ""})
				}
				for _, item := range middle {
					switch {
					case item.isDirectives:
						res = append(res, item)
					case len(item.text) > 0:
						res = append(res, outputItem{text: indent + item.text})
					default:
						res = append(res, outputItem{text: ""})
					}
				}
				if last.isDirectives {
					res = append(res, last)
					if len(after) > 0 {
						line = indent + after
						continue
					}
					break
				}
				if len(after) > 0 {
					line = indent + last.text + after
					continue
				}
				if len(last.text) > 0 {
					res = append(res, outputItem{text: indent + last.text})
				} else {
					res = append(res, outputItem{text: ""})
				}
				break
			}
			// single-line (or empty) chunk expansion
			single := ""
			if len(refItems) == 1 {
				single = refItems[0].text
			}
			if len(after) > 0 {
				acc += before + single
				line = after
				continue
			}
			if !isBlank(before) || len(single) > 0 {
				res = append(res, outputItem{text: acc + before + single})
			} else {
				res = append(res, outputItem{text: acc})
			}
			break
		}
	}
	return res, nil
}

func (n *NoFake) firstLocation(chunk string) (string, int) {
	if lines := n.chunks[chunk]; len(lines) > 0 {
		return lines[0].File, lines[0].Line
	}
	meta := n.meta[chunk]
	return meta.FirstFile, meta.FirstLine
}

func (n *NoFake) sortedChunkNames() []string {
	names := make([]string, 0, len(n.meta))
	for name := range n.meta {
		names = append(names, name)
	}
	slices.Sort(names)
	return names
}

// run executes the configured load, read, dump and output operations
func (n *NoFake) Run(out io.Writer) error {
	if n.cfg.DumpPath == "-" {
		if n.cfg.ListAll || n.cfg.ListRoots || len(n.cfg.Chunks) > 0 {
			return errors.New("Error, cannot write to stdout due to output ambiguity.")
		}
		n.cfg.NoOp = true
	}
	if n.cfg.LoadPath != "" {
		if err := n.LoadState(n.cfg.LoadPath); err != nil {
			return err
		}
	}
	files := n.cfg.Files
	if n.cfg.LoadPath != "-" && len(files) == 0 {
		files = []string{"-"}
	}
	for _, file := range files {
		if err := n.ReadFile(file); err != nil {
			return err
		}
	}
	if n.cfg.DumpPath != "" {
		if err := n.DumpState(n.cfg.DumpPath); err != nil {
			return err
		}
	}
	if n.cfg.NoOp {
		return nil
	}
	bw := bufio.NewWriter(out)
	defer bw.Flush()
	if n.cfg.ListAll {
		for _, name := range n.sortedChunkNames() {
			fmt.Fprintf(bw, "<<%s>>\n", name)
		}
		return bw.Flush()
	}
	if n.cfg.ListRoots {
		allChunks := n.sortedChunkNames()
		for _, chunk := range allChunks {
			file, line := n.firstLocation(chunk)
			if _, err := n.Extract(file, line, chunk); err != nil {
				return err
			}
		}
		for _, chunk := range allChunks {
			if n.meta[chunk].NExtractions == 1 {
				fmt.Fprintf(bw, "<<%s>>\n", chunk)
			}
		}
		return bw.Flush()
	}
	targets := n.cfg.Chunks
	if len(targets) == 0 {
		targets = []string{"*"}
	}
	for _, chunk := range targets {
		if _, ok := n.meta[chunk]; !ok {
			return fmt.Errorf("Error, the chunk <<%s>> was not defined.", chunk)
		}
	}
	for _, chunk := range targets {
		file, line := n.firstLocation(chunk)
		items, err := n.Extract(file, line, chunk)
		if err != nil {
			return err
		}
		for _, item := range items {
			if item.isDirectives {
				for _, d := range item.directives {
					if _, err := bw.WriteString(n.formatLineDirective(d.File, d.Line)); err != nil {
						return err
					}
				}
				continue
			}
			text := item.text
			if strings.Contains(text, escOpen) || strings.Contains(text, escClose) {
				text = strings.ReplaceAll(text, escOpen, "<<")
				text = strings.ReplaceAll(text, escClose, ">>")
			}
			if _, err := bw.WriteString(text); err != nil {
				return err
			}
			if err := bw.WriteByte('\n'); err != nil {
				return err
			}
		}
	}
	return bw.Flush()
}

func isChunkEnd(line string) bool {
	if !strings.HasPrefix(line, "@") {
		return false
	}
	if len(line) == 1 {
		return true
	}
	return isASCIIWhitespace(rune(line[1]))
}

func isASCIIWhitespace(r rune) bool {
	return r == ' ' || r == '\t' || r == '\n' || r == '\r' || r == '\f'
}

func isBlank(s string) bool {
	for _, r := range s {
		if !isASCIIWhitespace(r) {
			return false
		}
	}
	return true
}

func computeIndent(before string) string {
	if isBlank(before) {
		return before
	}
	// escaped "<<" or ">>" are 2 columns wide once unescaped
	s := strings.ReplaceAll(before, escOpen, "  ")
	s = strings.ReplaceAll(s, escClose, "  ")
	var b strings.Builder
	b.Grow(len(s))
	for _, r := range s {
		if isASCIIWhitespace(r) {
			b.WriteRune(r)
		} else {
			b.WriteByte(' ')
		}
	}
	return b.String()
}

// isTerminal provides a stdlib-only terminal check
// N.B.: os.ModeCharDevice is also set for "/dev/null"; swap in golang.org/x/term.IsTerminal
// if stricter TTY detection is required
func isTerminal(f *os.File) bool {
	fi, err := f.Stat()
	if err != nil {
		return false
	}
	return (fi.Mode() & os.ModeCharDevice) != 0
}

func parseArgs(args []string) (Config, string, error) {
	cfg := Config{
		LineFormat: defaultLineFormat,
	}
	for i := 0; i < len(args); i++ {
		arg := args[i]
		switch {
		case strings.HasPrefix(arg, "-L"):
			cfg.Sync = true
			if rest := arg[2:]; rest != "" {
				cfg.LineFormat = rest
			}
		case strings.HasPrefix(arg, "-R") && len(arg) > 2:
			cfg.Chunks = append(cfg.Chunks, arg[2:])
		case arg == "-v" || arg == "--version":
			cfg.ShowVersion = true
			return cfg, "", nil
		case arg == "--list-all":
			cfg.ListAll = true
		case arg == "--list-roots":
			cfg.ListRoots = true
		case arg == "--no-op":
			cfg.NoOp = true
		case strings.HasPrefix(arg, "--dump=") && len(arg) > len("--dump="):
			cfg.DumpPath = arg[len("--dump="):]
		case arg == "--dump":
			if i+1 >= len(args) {
				return cfg, arg, errors.New("Error, missing argument for \"--dump\".")
			}
			i++
			cfg.DumpPath = args[i]
		case strings.HasPrefix(arg, "--load=") && len(arg) > len("--load="):
			cfg.LoadPath = arg[len("--load="):]
		case arg == "--load":
			if i+1 >= len(args) {
				return cfg, arg, errors.New("Error, missing argument for \"--load\".")
			}
			i++
			cfg.LoadPath = args[i]
		case arg == "--error":
			cfg.StrictErrors = true
		case arg == "-filter":
			// ignored for notangle compatibility
			if i+1 < len(args) {
				i++
			}
		case strings.HasPrefix(arg, "-") && len(arg) > 1:
			return cfg, arg, fmt.Errorf("Error, unknown argument %q", arg)
		default:
			cfg.Files = append(cfg.Files, arg)
		}
	}
	return cfg, "", nil
}

func printVersion(w io.Writer) {
	fmt.Fprint(w, `    (c) 2023 C. Tarbide <ctarbide@tuta.io>
    (c) 2002 Christian Lindig <lindig@eecs.harvard.edu>

    NoFake is derived from the public domain NegWeb 1.0.1
    http://boswa.com/misc/negweb by Darrell Johnson <darrell@boswa.com>.
`)
}

func printUsage(w io.Writer, badArg string) {
	fmt.Fprintf(w, `Unknown command line argument %q.

Usage:

    nofake [-Rchunk ...] [-L[format]] [--dump state] \
           [--load state] [--error] [file] ...

    nofake [--version | -v]

    nofake [--list-all] [file] ...

    nofake [--list-roots] [file] ...
`, badArg)
}

func main() {
	cfg, badArg, err := parseArgs(os.Args[1:])
	if err != nil {
		if badArg != "" {
			printUsage(os.Stderr, badArg)
		} else {
			fmt.Fprintln(os.Stderr, err)
		}
		os.Exit(1)
	}
	if cfg.ShowVersion {
		printVersion(os.Stdout)
		return
	}
	app := NewNoFake(cfg, os.Stderr)
	if err := app.Run(os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
