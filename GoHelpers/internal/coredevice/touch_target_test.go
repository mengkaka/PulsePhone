package coredevice

import (
	"bytes"
	"reflect"
	"testing"
	"time"
)

func testTouchscreen(uuid string, id uint64) map[string]any {
	return map[string]any{"_ServiceID": XPCUInt64(id), "PrimaryUsagePage": XPCUInt64(13), "PrimaryUsage": XPCUInt64(4), "UniversalControlBuiltIn": true, "displayUUID": uuid}
}
func innerTouchGeometry() map[string]any {
	return map[string]any{"logicalWidth": "2670", "logicalHeight": "1878", "orientation": "landscapeRight"}
}
func TestTouchscreenRequiresUnambiguousMatchingTarget(t *testing.T) {
	for _, name := range []string{"valid", "coverOnly", "duplicateID", "duplicateTarget", "missingID", "zero", "wrongUsage", "notBuiltIn", "noActive", "missingDisplayID", "duplicateDisplayID", "halfTurn", "wrongSize", "missingGeometry", "missingBinding", "malformed"} {
		t.Run(name, func(t *testing.T) {
			panels := panelFixture(true)
			g := innerTouchGeometry()
			h := testTouchscreen("inside", 711)
			services := []any{h, testTouchscreen("cover", 708), map[string]any{"_ServiceID": XPCUInt64(512)}}
			switch name {
			case "coverOnly":
				services = services[1:]
			case "duplicateID":
				h["_ServiceID"] = XPCUInt64(708)
			case "duplicateTarget":
				services = append(services, testTouchscreen("inside", 712))
			case "missingID":
				delete(h, "_ServiceID")
			case "zero":
				h["_ServiceID"] = XPCUInt64(0)
			case "wrongUsage":
				h["PrimaryUsage"] = XPCUInt64(2)
			case "notBuiltIn":
				h["UniversalControlBuiltIn"] = false
			case "noActive":
				panels[1]["active"] = false
			case "missingDisplayID":
				delete(panels[1], "uniqueId")
			case "duplicateDisplayID":
				panels[0]["uniqueId"] = "inside"
			case "halfTurn":
				panels[1]["currentOrientation"] = "rot270"
			case "wrongSize":
				g["logicalWidth"] = "2034"
			case "missingGeometry":
				g = nil
			case "missingBinding":
				delete(h, "displayUUID")
			case "malformed":
				services = append(services, nil)
			}
			id, err := matchTouchscreen(panels, services, g)
			if name == "valid" {
				if err != nil || id != 711 {
					t.Fatal(id, err)
				}
			} else if err == nil || id != 0 {
				t.Fatalf("unsafe target %d", id)
			}
		})
	}
}

type touchConn struct {
	deadlineRecordingConn
	input, output bytes.Buffer
}

func (c *touchConn) Read(b []byte) (int, error)  { return c.input.Read(b) }
func (c *touchConn) Write(b []byte) (int, error) { return c.output.Write(b) }
func (c *touchConn) inventory(t *testing.T, services []any) {
	t.Helper()
	data, err := EncodeXPCWrapper(map[string]any{"connectedServices": services}, 1, false)
	if err != nil {
		t.Fatal(err)
	}
	encoded, err := (HTTP2Frame{Type: HTTP2Data, StreamID: 1, Payload: data}).Encode()
	if err != nil {
		t.Fatal(err)
	}
	c.input.Write(encoded)
}
func (c *touchConn) targets(t *testing.T) []uint64 {
	t.Helper()
	var ids []uint64
	for c.output.Len() > 0 {
		frame, err := ReadHTTP2Frame(&c.output, RemoteXPCMaxMessage)
		if err != nil {
			t.Fatal(err)
		}
		wrapper, err := DecodeXPCWrapper(frame.Payload, RemoteXPCMaxMessage)
		if err != nil {
			t.Fatal(err)
		}
		payload := wrapper.Payload.(map[string]any)["payload"].(map[string]any)
		if _, ok := payload["connectedServices"]; ok {
			ids = append(ids, 0)
			continue
		}
		send := payload["send"].(map[string]any)
		ids = append(ids, numberValue(send["_1"]))
	}
	return ids
}
func TestTouchTargetBoundThroughReleaseAndRecheckedOnNextGesture(t *testing.T) {
	conn := &touchConn{}
	hid := &CoreDeviceService{remote: NewRemoteXPCConnection(conn)}
	open := true
	b := &Backend{builtInCount: 2, tunnel: &CoreDeviceTunnelLease{}, services: map[string]*CoreDeviceService{coreDeviceServiceHID: hid, coreDeviceServiceButton: {}}, streams: map[string]*backendStream{}, captureInventory: func(time.Time) ([]map[string]any, error) { return panelFixture(open), nil }}
	deadline := time.Now().Add(time.Second)
	inventory := []any{testTouchscreen("inside", 711), testTouchscreen("cover", 708)}
	conn.inventory(t, inventory)
	stream := streamMessage("s", "d", "i", "coredevice.pointerStream")
	args := innerTouchGeometry()
	args["routeID"] = "coredevice.pointerStream"
	stream.Payload["streamPayload"] = args
	if err := b.OpenStream(stream, deadline); err != nil {
		t.Fatal(err)
	}
	stream.Payload["framePayload"] = map[string]any{"kind": "begin", "x": "0.5", "y": "0.5"}
	if err := b.SendFrame(stream, deadline); err != nil {
		t.Fatal(err)
	}
	open = false
	if err := b.CloseStream(stream, deadline); err != nil {
		t.Fatal(err)
	}
	conn.inventory(t, inventory)
	if err := b.OpenStream(stream, deadline); err == nil || len(b.streams) != 0 {
		t.Fatal("stale geometry opened")
	}
	conn.inventory(t, inventory)
	payload := map[string]any{"logicalWidth": "1398", "logicalHeight": "2034", "orientation": "portrait", "frames": []any{map[string]any{"kind": "begin", "x": "0.5", "y": "0.5", "elapsedMs": int64(0)}, map[string]any{"kind": "end", "x": "0.5", "y": "0.5", "elapsedMs": int64(1)}}}
	if _, err := b.touch(payload, deadline); err != nil {
		t.Fatal(err)
	}
	conn.inventory(t, inventory[:1])
	if _, err := b.touch(payload, deadline); err == nil {
		t.Fatal("missing cover accepted")
	}
	if got := conn.targets(t); !reflect.DeepEqual(got, []uint64{0, 711, 711, 0, 0, 708, 708, 0}) {
		t.Fatal(got)
	}
	b.builtInCount = 1
	if _, err := b.touch(payload, deadline); err != nil {
		t.Fatal(err)
	}
	if got := conn.targets(t); !reflect.DeepEqual(got, []uint64{257, 257}) {
		t.Fatal(got)
	}
}
