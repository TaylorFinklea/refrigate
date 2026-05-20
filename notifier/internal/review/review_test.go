package review

import "testing"

func TestSmoke(t *testing.T) {
	if Version == "" {
		t.Fatal("Version should be set")
	}
}
