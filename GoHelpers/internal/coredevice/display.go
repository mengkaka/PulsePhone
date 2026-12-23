package coredevice

import (
	"errors"
	"strings"
	"time"
)

// CoreDevice keeps the cover panel primary even when a different built-in
// display is active. External entries include virtual displays and are never
// candidates for device control or capture.
func builtInDisplays(response map[string]any) ([]map[string]any, error) {
	displays, ok := response["displays"].([]any)
	if !ok {
		return nil, errors.New("invalid display inventory")
	}
	var internal []map[string]any
	for _, v := range displays {
		d, ok := v.(map[string]any)
		external, known := d["external"].(bool)
		if !ok || !known {
			return nil, errors.New("invalid display entry")
		}
		if !external {
			internal = append(internal, d)
		}
	}
	if len(internal) == 0 {
		return nil, errors.New("no built-in display")
	}
	return internal, nil
}

func activeDisplay(internal []map[string]any) (map[string]any, error) {
	if len(internal) == 1 {
		if internal[0]["primary"] != true {
			return nil, errors.New("primary display unavailable")
		}
		return internal[0], nil
	}
	var selected map[string]any
	for _, d := range internal {
		active, ok := d["active"].(bool)
		if !ok || (active && selected != nil) {
			return nil, errors.New("ambiguous active display")
		}
		if active {
			selected = d
		}
	}
	if selected == nil {
		return nil, errors.New("no active display")
	}
	return selected, nil
}

// No panel identity crosses the Helper boundary. Re-read before and after a
// targeted capture instead of caching which panel was active at warm-up.
type captureDisplay struct {
	id          string
	orientation string
}

func (backend *Backend) currentCaptureDisplay(deadline time.Time) (captureDisplay, error) {
	var target captureDisplay
	panels, err := backend.captureInventory(deadline)
	if err != nil {
		return target, err
	}
	if len(panels) < 2 {
		return target, errors.New("display topology changed")
	}
	d, err := activeDisplay(panels)
	if err != nil {
		return target, err
	}
	id, err := uniquePanelID(panels, d)
	if err != nil {
		return target, err
	}
	geo, err := projectDisplay(d)
	if err != nil {
		return target, err
	}
	return captureDisplay{id: id, orientation: stringValue(geo["orientation"])}, nil
}

func uniquePanelID(panels []map[string]any, d map[string]any) (string, error) {
	id, _ := d["uniqueId"].(string)
	if strings.TrimSpace(id) == "" {
		return "", errors.New("missing display identity")
	}
	matches := 0
	for _, p := range panels {
		if p["uniqueId"] == id {
			matches++
		}
	}
	if matches != 1 {
		return "", errors.New("ambiguous display identity")
	}
	return id, nil
}
