package coredevice

import (
	"context"
	"os"
	"reflect"
	"testing"
	"time"
)

func panelFixture(open bool) []map[string]any {
	return []map[string]any{
		{"uniqueId": "cover", "external": false, "primary": true, "active": !open, "nativeSize": []any{int64(1398), int64(2034)}, "currentOrientation": "rot0"},
		{"uniqueId": "inside", "external": false, "primary": false, "active": open, "nativeSize": []any{int64(1878), int64(2670)}, "currentOrientation": "rot90"},
	}
}

func TestActivePanelProjection(t *testing.T) {
	for _, open := range []bool{true, false} {
		panels := panelFixture(open)
		result, err := displayGeometryResult(map[string]any{"displays": []any{panels[1], map[string]any{"external": true, "primary": true, "active": true}, panels[0]}})
		if err != nil {
			t.Fatal(err)
		}
		w, h, orientation := int64(1398), int64(2034), "portrait"
		if open {
			w, h, orientation = 2670, 1878, "landscapeRight"
		}
		if result["logicalWidth"] != w || result["logicalHeight"] != h || result["orientation"] != orientation || len(result) != 5 {
			t.Fatalf("geometry %v", result)
		}
	}
	for _, value := range []any{true, nil, "false"} {
		p := panelFixture(true)
		p[0]["active"] = value
		if _, err := activeDisplay(p); err == nil {
			t.Errorf("accepted ambiguous active state: %v", value)
		}
	}
	p := panelFixture(true)
	p[1]["active"] = false
	if _, err := activeDisplay(p); err == nil {
		t.Error("selected inactive primary")
	}
}

type targetedCaptureStub struct {
	testScreenshotCaptureService
	target any
}

func (s *targetedCaptureStub) InvokeWithDeadline(_ string, input map[string]any, _ string, _ time.Time) (map[string]any, error) {
	s.target = input["displayUniqueID"]
	return map[string]any{"image": testScreenshotPNG("black"), "imageFormat": "png"}, nil
}

func TestTargetedCaptureOnlyPublishesForStablePanel(t *testing.T) {
	for _, name := range []string{"inner", "outer", "switched", "rotated", "missing", "duplicate", "cancelled"} {
		t.Run(name, func(t *testing.T) {
			service := &targetedCaptureStub{}
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			reads := 0
			b := &Backend{captureInventory: func(time.Time) ([]map[string]any, error) {
				reads++
				panels := panelFixture(name != "outer" && !(name == "switched" && reads > 1))
				switch name {
				case "cancelled":
					if reads > 1 {
						cancel()
					}
				case "rotated":
					if reads > 1 {
						panels[1]["currentOrientation"] = "rot0"
					}
				case "missing":
					delete(panels[1], "uniqueId")
				case "duplicate":
					panels[0]["uniqueId"] = "inside"
				}
				return panels, nil
			}, openScreenshotService: func(time.Time) (screenshotCaptureService, error) { return service, nil }}
			provider, order := b.probeScreenshotProviders(time.Now().Add(time.Second))
			if provider != "coreDevice" || !reflect.DeepEqual(order, []string{"coreDevice"}) {
				t.Fatal(provider, order)
			}
			reads = 0
			payload, path := screenshotRoutePayload(t)
			payload["captureProviderOrder"] = []any{"coreDevice"}
			result, err := b.screenshotWithContext(ctx, payload, time.Now().Add(time.Second))
			data, readErr := os.ReadFile(path)
			if readErr != nil {
				t.Fatal(readErr)
			}
			if name != "inner" && name != "outer" {
				if err == nil || len(data) != 0 {
					t.Fatal("published unstable capture")
				}
				return
			}
			target := "inside"
			if name == "outer" {
				target = "cover"
			}
			if err != nil || service.target != target || !reflect.DeepEqual(data, testScreenshotPNG("black")) || result["captureProvider"] != "coreDevice" {
				t.Fatal(err, service.target, len(data))
			}
		})
	}
}
