package coredevice

import (
	"errors"
	"strconv"
	"strings"
	"time"
)

// Only the topology is generation-scoped. Never cache the active panel or
// derive a service number from displayId, device model or enumeration order.
func (b *Backend) touchTarget(hid *CoreDeviceService, expected map[string]any, deadline time.Time) (uint64, error) {
	b.mu.Lock()
	count := b.builtInCount
	b.mu.Unlock()
	if count == 1 {
		return touchscreenServiceID, nil
	}
	if b.captureInventory == nil {
		return 0, errors.New("missing display inventory")
	}
	deadline = shorterDeadline(deadline, time.Now().Add(1500*time.Millisecond))
	if count == 0 {
		panels, err := b.captureInventory(deadline)
		if err != nil || len(panels) == 0 {
			return 0, errors.New("display topology unavailable")
		}
		if len(panels) == 1 {
			if _, err := activeDisplay(panels); err != nil {
				return 0, err
			}
			return touchscreenServiceID, nil
		}
	}
	services, err := readHIDInventory(hid, deadline)
	if err != nil {
		return 0, err
	}
	// Read the current display last, immediately before admitting the gesture.
	panels, err := b.captureInventory(deadline)
	if err != nil || len(panels) < 2 || time.Now().After(deadline) {
		return 0, errors.New("active display unavailable")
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

func matchTouchscreen(panels []map[string]any, services []any, expected map[string]any) (uint64, error) {
	panel, err := activeDisplay(panels)
	if err != nil {
		return 0, err
	}
	id, err := uniquePanelID(panels, panel)
	if err != nil {
		return 0, err
	}
	geometry, err := projectDisplay(panel)
	if err != nil {
		return 0, err
	}
	if expected["orientation"] != geometry["orientation"] ||
		expected["logicalWidth"] != strconv.FormatInt(geometry["logicalWidth"].(int64), 10) ||
		expected["logicalHeight"] != strconv.FormatInt(geometry["logicalHeight"].(int64), 10) {
		return 0, errors.New("touch geometry changed")
	}
	var target uint64
	seen := make(map[uint64]bool)
	for _, raw := range services {
		service, ok := raw.(map[string]any)
		if !ok {
			return 0, errors.New("invalid HID service")
		}
		sid := numberValue(service["_ServiceID"])
		if sid == 0 || seen[sid] {
			return 0, errors.New("invalid HID identity")
		}
		seen[sid] = true
		if numberValue(service["PrimaryUsagePage"]) != 13 || numberValue(service["PrimaryUsage"]) != 4 || service["UniversalControlBuiltIn"] != true {
			continue
		}
		uuid, _ := service["displayUUID"].(string)
		if strings.TrimSpace(uuid) == "" {
			return 0, errors.New("unbound built-in touchscreen")
		}
		if uuid != id {
			continue
		}
		if target != 0 {
			return 0, errors.New("ambiguous touchscreen")
		}
		target = sid
	}
	if target == 0 {
		return 0, errors.New("no active touchscreen")
	}
	return target, nil
}
