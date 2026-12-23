package imagecatalog

import (
	"flag"
	"io"
	"testing"
)

func TestStartupChannel(t *testing.T) {
	const arg = "--developer-image-catalog-channel"
	for _, tc := range []struct {
		args []string
		want string
	}{
		{nil, "Catalog"}, {[]string{arg, "release"}, "Catalog"}, {[]string{arg, "dev"}, "Catalog-dev"},
		{[]string{arg, "dev", arg, "release"}, ""}, {[]string{arg, "../Catalog"}, ""}, {[]string{arg, ""}, ""},
	} {
		f := flag.NewFlagSet("test", flag.ContinueOnError)
		f.SetOutput(io.Discard)
		o := Bind(f)
		err := f.Parse(tc.args)
		if tc.want == "" {
			if err == nil {
				t.Fatalf("accepted %v", tc.args)
			}
			continue
		}
		d, e := o.Channel.Directory()
		if err != nil || e != nil || d != tc.want || o.Specified != (tc.args != nil) {
			t.Fatalf("%v: %q %v %v", tc.args, d, err, e)
		}
	}
	if _, err := Channel(255).Directory(); err == nil {
		t.Fatal("invalid internal channel accepted")
	}
}
