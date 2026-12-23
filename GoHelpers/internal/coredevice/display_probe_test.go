package coredevice

import (
	"bytes"
	"crypto/sha256"
	"image/png"
	"os"
	"testing"
	"time"
)

// Read-only engineering probe. Do not log user content, device identifiers or retain temporary images.
func TestDisplayInventoryAndCaptureProbe(t *testing.T) {
	udid := os.Getenv("PULSEPHONE_REAL_DEVICE_UDID")
	if udid == "" || os.Getenv("PULSEPHONE_DISPLAY_PROBE") != "1" {
		t.Skip("requires explicit display probe opt-in")
	}
	backend, err := NewBackend(udid, 1, map[string]string{
		"appControl":  "com.apple.coredevice.appservice",
		"button":      "com.apple.coredevice.hid.indigo",
		"hid":         "com.apple.coredevice.hid.universalhidservice",
		"keyboard":    "com.apple.coredevice.hid.universalhidservice",
		"orientation": "com.apple.coredevice.devicecontrol",
		"pasteboard":  "com.apple.coredevice.pasteboardservice",
		"screenshot":  "com.apple.coredevice.screencaptureservice",
	})
	if err != nil {
		t.Fatal(err)
	}
	defer backend.Close()
	deadline := time.Now().Add(45 * time.Second)
	warm, err := backend.Warm(deadline)
	if err != nil {
		t.Fatal(err)
	}
	order, ok := warm["screenshotAttemptOrder"].([]any)
	if !ok || len(order) != 1 || order[0] != "coreDevice" {
		t.Fatalf("expected multi-panel capture plan, got %v", order)
	}
	geometry, err := backend.displayGeometry(deadline)
	if err != nil {
		t.Fatal(err)
	}
	t.Log("interaction", geometry)
	payload, path := screenshotRoutePayload(t)
	payload["captureProviderOrder"] = order
	payload["commandID"] = "element.snapshot"
	result, err := backend.screenshot(payload, deadline)
	if err != nil {
		t.Fatal(err)
	}
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	m, err := png.Decode(bytes.NewReader(b))
	if err != nil {
		t.Fatal(err)
	}
	bounds := m.Bounds()
	w, h := geometry["logicalWidth"].(int64), geometry["logicalHeight"].(int64)
	if (bounds.Dx() > bounds.Dy()) != (w > h) {
		t.Fatal("capture and interaction orientations differ")
	}
	nonblack := false
	for y := 0; y < bounds.Dy() && !nonblack; y++ {
		for x := 0; x < bounds.Dx(); x++ {
			r, g, b, _ := m.At(x, y).RGBA()
			if r|g|b != 0 {
				nonblack = true
				break
			}
		}
	}
	t.Logf("provider=%s bounds=%v nonblack=%t sha256=%x", result["captureProvider"], bounds, nonblack, sha256.Sum256(b))
}
