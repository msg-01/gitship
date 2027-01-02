package main

import (
	"bufio"
	"strings"
	"testing"
)

func TestZeroGoesBackOnlyOnPages(t *testing.T) {
	defer func(p bool, in *bufio.Reader) { paged, input = p, in }(paged, input)
	for _, c := range []struct {
		paged bool
		typed string
		want  int
	}{{true, "0\n", -1}, {false, "0\n", 0}, {true, "\n", 2}, {true, "1\n", 1}} {
		paged, input = c.paged, bufio.NewReader(strings.NewReader(c.typed))
		if got := choose("q", []string{"a", "b"}, 2); got != c.want {
			t.Fatal(c, got)
		}
	}
}
