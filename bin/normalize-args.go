package main

import (
	"bufio"
	"bytes"
	"errors"
	"fmt"
	"io"
	"os"
	"regexp"
	"strings"
)

type parseMode uint8

const (
	modeWhitespace parseMode = iota
	modeUnquoted
	modeSingleQuoted
	modeDoubleQuoted
)

func (m parseMode) String() string {
	switch m {
	case modeWhitespace:
		return "whitespace"
	case modeUnquoted:
		return "unquoted"
	case modeSingleQuoted:
		return "single-quoted"
	case modeDoubleQuoted:
		return "double-quoted"
	default:
		return fmt.Sprintf("unknown(%d)", m)
	}
}

// to get rid of comments
var commentLineRe = regexp.MustCompile("(?m)^[ \t]*#.*\n")

func isSpace(b byte) bool {
	switch b {
	case ' ', '\t', '\n', '\r', '\f', '\v':
		return true
	default:
		return false
	}
}

// the trims below removes redundant empty single quote pairs
func quoteArg(raw string) string {
	if raw == "" {
		return "''"
	}
	escaped := strings.ReplaceAll(raw, "'", `'"'"'`)
	quoted := "'" + escaped + "'"
	quoted = strings.TrimPrefix(quoted, "''")
	quoted = strings.TrimSuffix(quoted, "''")
	return quoted
}

func NormalizeArgs(input []byte) ([]string, error) {
	var args []string
	var acc []byte
	mode := modeWhitespace
	for i := 0; i < len(input); i++ {
		a := input[i]
		switch mode {
		case modeWhitespace:
			if isSpace(a) {
				continue
			}
			if a == '\\' && i + 1 < len(input) && input[i + 1] == '\n' {
				i++ // line continuation
				continue
			}
			switch a {
			case '\'':
				mode = modeSingleQuoted
			case '"':
				mode = modeDoubleQuoted
			default:
				mode = modeUnquoted
				i-- // re-process current byte in unquoted mode
			}
		case modeUnquoted:
			switch {
			case a == '\\':
				if i + 1 >= len(input) {
					return nil, errors.New("syntax error: no quoting character")
				}
				i++
				if input[i] != '\n' {
					// simply escape, otherwise it is
					// a line continuation (ignored)
					acc = append(acc, input[i])
				}
			case a == '\'':
				mode = modeSingleQuoted
			case a == '"':
				mode = modeDoubleQuoted
			case isSpace(a):
				mode = modeWhitespace
				args = append(args, quoteArg(string(acc)))
				acc = acc[:0]
			default:
				acc = append(acc, a)
			}
		case modeSingleQuoted:
			if a == '\'' {
				mode = modeUnquoted
			} else {
				acc = append(acc, a)
			}

		case modeDoubleQuoted:
			switch a {
			case '\\':
				if i + 1 < len(input) {
					next := input[i + 1]
					i++
					switch next {
					case '\\', '$', '`', '"':
						acc = append(acc, next)
					case '\n': // line continuation
					default:
						acc = append(acc, '\\', next)
					}
				} else {
					// backslash is preserved in
					// double quoted mode,
					// cf. unquoted mode
					acc = append(acc, '\\')
				}
			case '"':
				mode = modeUnquoted
			default:
				acc = append(acc, a)
			}
		}
	}
	if mode == modeUnquoted {
		args = append(args, quoteArg(string(acc)))
	} else if len(acc) > 0 || mode != modeWhitespace {
		return nil, fmt.Errorf("syntax error, mode: %s", mode)
	}
	return args, nil
}

func readInput(paths []string) ([]byte, error) {
	if len(paths) == 0 {
		return io.ReadAll(os.Stdin)
	}
	var buf bytes.Buffer
	for _, path := range paths {
		if path == "-" {
			if _, err := io.Copy(&buf, os.Stdin); err != nil {
				return nil, err
			}
			continue
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return nil, err
		}
		buf.Write(data)
	}
	return buf.Bytes(), nil
}

func run(paths []string, out io.Writer) error {
	raw, err := readInput(paths)
	if err != nil {
		return err
	}
	cleaned := commentLineRe.ReplaceAll(raw, nil)
	args, err := NormalizeArgs(cleaned)
	if err != nil {
		return err
	}
	bw := bufio.NewWriter(out)
	for _, arg := range args {
		if _, err := fmt.Fprintln(bw, arg); err != nil {
			return err
		}
	}
	return bw.Flush()
}

func main() {
	if err := run(os.Args[1:], os.Stdout); err != nil {
		fmt.Fprintf(os.Stderr, "%s: %v\n", os.Args[0], err)
		os.Exit(1)
	}
}
