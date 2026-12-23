// Package imagecatalog defines the closed set of catalog channels used by both helpers.
package imagecatalog

import (
	"errors"
	"flag"
)

type Channel uint8

const (
	Release Channel = iota // Legacy launches without a flag use release only.
	Dev
)

func (c Channel) Directory() (string, error) {
	switch c {
	case Release:
		return "Catalog", nil
	case Dev:
		return "Catalog-dev", nil
	default:
		return "", errors.New("invalid catalog channel")
	}
}

// Bind registers a startup-only option. Values are never interpreted as paths.
func Bind(flags *flag.FlagSet) *Option {
	option := &Option{}
	flags.Func("developer-image-catalog-channel", "release or dev", func(value string) error {
		if option.Specified {
			return errors.New("duplicate catalog channel")
		}
		switch value {
		case "release":
			option.Channel = Release
		case "dev":
			option.Channel = Dev
		default:
			return errors.New("invalid catalog channel")
		}
		option.Specified = true
		return nil
	})
	return option
}

type Option struct {
	Channel   Channel
	Specified bool
}
