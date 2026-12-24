package coredevice

import (
	"errors"
	"strconv"
	"strings"
	"time"
)

// Indigo DigitizerTarget is a display selector, not a Universal HID service ID.
type digitizerTarget uint64

const (
	mainScreen           digitizerTarget = 0
	lastDigitizerDisplay digitizerTarget = 10
	unavailableDigitizer digitizerTarget = ^digitizerTarget(0)
)

type touchTargets struct {
	hidServiceID uint64
	digitizer    digitizerTarget
}

func panelDigitizerTarget(panels []map[string]any, active map[string]any) digitizerTarget {
	id, ok := unsignedNumber(active["displayId"])
	if !ok || id == 0 || digitizerTarget(id) > lastDigitizerDisplay {
		return unavailableDigitizer
	}
	matches := 0
	for _, panel := range panels {
		if other, ok := unsignedNumber(panel["displayId"]); ok && other == id {
			matches++
		}
	}
	if matches != 1 {
		return unavailableDigitizer
	}
	return digitizerTarget(id)
}

// Only the topology is generation-scoped. Never cache the active panel or
// derive a service number from displayId, device model or enumeration order.
func (b *Backend) touchTarget(hid *CoreDeviceService, expected map[string]any, deadline time.Time) (touchTargets, error) {
	b.mu.Lock()
	count := b.builtInCount
	b.mu.Unlock()
	if count == 1 {
		return touchTargets{hidServiceID: touchscreenServiceID, digitizer: mainScreen}, nil
	}
	if b.captureInventory == nil {
		return touchTargets{}, errors.New("missing display inventory")
	}
	deadline = shorterDeadline(deadline, time.Now().Add(1500*time.Millisecond))
	if count == 0 {
		panels, err := b.captureInventory(deadline)
		if err != nil || len(panels) == 0 {
			return touchTargets{}, errors.New("display topology unavailable")
		}
		if len(panels) == 1 {
			if _, err := activeDisplay(panels); err != nil {
				return touchTargets{}, err
			}
			return touchTargets{hidServiceID: touchscreenServiceID, digitizer: mainScreen}, nil
		}
	}
	services, err := readHIDInventory(hid, deadline)
	if err != nil {
		return touchTargets{}, err
	}
	// Read the current display last, immediately before admitting the gesture.
	panels, err := b.captureInventory(deadline)
	if err != nil || len(panels) < 2 || time.Now().After(deadline) {
		return touchTargets{}, errors.New("active display unavailable")
	}
	return matchTouchscreen(panels, services, expected)
}

func readHIDInventory(hid *CoreDeviceService, deadline time.Time) ([]any, error) {
	response, err := hid.RequestAndReceiveWithDeadline(map[string]any{
		"featureIdentifier": "com.apple.coredevice.feature.remote.universalhidservice",
		"messageType":       "Request",
		"payload":           map[string]any{"connectedServices": map[string]any{}},
	}, deadline)
	if err != nil {
		return nil, err
	}
	raw, ok := response["connectedServices"].([]any)
	if !ok {
		return nil, errors.New("invalid HID inventory")
	}
	return raw, nil
}

func matchTouchscreen(panels []map[string]any, services []any, expected map[string]any) (touchTargets, error) {
	panel, err := activeDisplay(panels)
	if err != nil {
		return touchTargets{}, err
	}
	id, err := uniquePanelID(panels, panel)
	if err != nil {
		return touchTargets{}, err
	}
	geometry, err := projectDisplay(panel)
	if err != nil {
		return touchTargets{}, err
	}
	if expected["orientation"] != geometry["orientation"] ||
		expected["logicalWidth"] != strconv.FormatInt(geometry["logicalWidth"].(int64), 10) ||
		expected["logicalHeight"] != strconv.FormatInt(geometry["logicalHeight"].(int64), 10) {
		return touchTargets{}, errors.New("touch geometry changed")
	}
	var target uint64
	seen := make(map[uint64]bool)
	for _, raw := range services {
		service, ok := raw.(map[string]any)
		if !ok {
			return touchTargets{}, errors.New("invalid HID service")
		}
		sid := numberValue(service["_ServiceID"])
		if sid == 0 || seen[sid] {
			return touchTargets{}, errors.New("invalid HID identity")
		}
		seen[sid] = true
		if numberValue(service["PrimaryUsagePage"]) != 13 || numberValue(service["PrimaryUsage"]) != 4 || service["UniversalControlBuiltIn"] != true {
			continue
		}
		uuid, _ := service["displayUUID"].(string)
		if strings.TrimSpace(uuid) == "" {
			return touchTargets{}, errors.New("unbound built-in touchscreen")
		}
		if uuid != id {
			continue
		}
		if target != 0 {
			return touchTargets{}, errors.New("ambiguous touchscreen")
		}
		target = sid
	}
	if target == 0 {
		return touchTargets{}, errors.New("no active touchscreen")
	}
	return touchTargets{hidServiceID: target, digitizer: panelDigitizerTarget(panels, panel)}, nil
}
