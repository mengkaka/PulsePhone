package coredevice

import (
	"context"
	"errors"
	"fmt"
	"net"
	"reflect"
	"testing"
	"time"

	"pulsephone/GoHelpers/internal/protocol"
)

func TestPersonalizedRequestFailureMatchesPythonLifecycle(t *testing.T) {
	tss := personalizedRequestFailure(personalizationServiceUnavailableError())
	if tss.Code != "personalizationServiceUnavailable" || tss.Phase != "personalizationTSS" || tss.RetireGeneration {
		t.Fatalf("TSS failure = %#v", tss)
	}

	integrity := personalizedRequestFailure(errImageIntegrity)
	if integrity.Code != "developerImageIntegrityFailed" || integrity.Phase != "validating" || !integrity.RetireGeneration {
		t.Fatalf("integrity failure = %#v", integrity)
	}
	other := personalizedRequestFailure(personalizedError("developerSupportUnavailable"))
	if other.Code != "developerSupportUnavailable" || other.Phase != "startingDeviceServices" || !other.RetireGeneration {
		t.Fatalf("personalized failure = %#v", other)
	}
	probe := personalizedRequestFailure(personalizedErrorAt("service unavailable", "probingServices"))
	if probe.Code != "developerSupportUnavailable" || probe.Phase != "probingServices" || !probe.RetireGeneration {
		t.Fatalf("post-mount probe failure = %#v", probe)
	}
}

func TestBackendBindsRuntimeGenerationAndReconnectsCoordinator(t *testing.T) {
	backend, err := NewBackendForRuntime(9, 11, "device", 4, testServiceNames())
	if err != nil {
		t.Fatal(err)
	}
	if backend.runtimeEpoch != 9 || backend.executorGeneration != 11 {
		t.Fatalf("backend identity = runtime %d generation %d", backend.runtimeEpoch, backend.executorGeneration)
	}
	if err := backend.Reattach(5); err != nil {
		t.Fatal(err)
	}
	if backend.connectionEpoch != 5 {
		t.Fatalf("connection epoch = %d", backend.connectionEpoch)
	}
	if err := backend.RetireGeneration("incompatible"); err != nil {
		t.Fatal(err)
	}
	if err := backend.Close(); err != nil {
		t.Fatal(err)
	}
	if err := backend.Reattach(6); err == nil {
		t.Fatal("closed backend accepted reconnect")
	}
}

func TestBackendRejectsStaleOrDuplicateReattachWithoutDiscardingStreams(t *testing.T) {
	backend, err := NewBackendForRuntime(9, 11, "device", 4, testServiceNames())
	if err != nil {
		t.Fatal(err)
	}
	defer backend.Close()
	stream := &backendStream{route: "coredevice.pointerStream"}
	backend.streams["session"] = stream
	backend.keyboardID = 99
	backend.keyboardReady = true

	if err := backend.Reattach(4); err != nil {
		t.Fatalf("duplicate epoch reattach: %v", err)
	}
	if backend.streams["session"] != stream || backend.keyboardID != 99 || !backend.keyboardReady {
		t.Fatal("duplicate epoch discarded active backend state")
	}
	if err := backend.Reattach(3); err == nil {
		t.Fatal("stale reattach accepted")
	}
	if backend.streams["session"] != stream || backend.keyboardID != 99 || !backend.keyboardReady {
		t.Fatal("stale reattach discarded active backend state")
	}
}

func TestBackendWarmReportsAlreadyReadyForCachedGeneration(t *testing.T) {
	backend := &Backend{
		tunnel:             &CoreDeviceTunnelLease{},
		services:           map[string]*CoreDeviceService{coreDeviceServiceHID: {}},
		executorGeneration: 11,
		surfaceRevision:    "surface.test",
	}
	result, err := backend.Execute(protocol.Message{Payload: map[string]any{
		"backendPayload":      map[string]any{"operation": "warmGeneration", "preparationGroupID": PreparationGroupID},
		"executorOperationID": "coredevice.warmGeneration",
	}})
	if err != nil {
		t.Fatal(err)
	}
	if result["disposition"] != "alreadyReady" || result["executorGeneration"] != uint64(11) || result["surfaceRevision"] != "surface.test" {
		t.Fatalf("warm result = %#v", result)
	}
}

func TestBackendWarmSelectsFirstAvailableScreenshotProvider(t *testing.T) {
	opened := []string{}
	core := &testScreenshotCaptureService{}
	backend := &Backend{
		tunnel:             &CoreDeviceTunnelLease{},
		services:           map[string]*CoreDeviceService{coreDeviceServiceHID: {}},
		executorGeneration: 11,
		surfaceRevision:    "surface.test",
		openDVTScreenshot: func(string, time.Time) (reusableScreenshotProvider, error) {
			opened = append(opened, "dvt")
			return nil, errors.New("DVT unavailable")
		},
		openScreenshotService: func(time.Time) (screenshotCaptureService, error) {
			opened = append(opened, "coreDevice")
			return core, nil
		},
		openAXAuditScreenshot: func(string, time.Time) (reusableScreenshotProvider, error) {
			opened = append(opened, "axAudit")
			return &testReusableScreenshotProvider{image: []byte("unused")}, nil
		},
	}
	value, err := backend.Warm(time.Now().Add(time.Second))
	if err != nil {
		t.Fatal(err)
	}
	if value["screenshotProvider"] != "coreDevice" {
		t.Fatalf("provider = %#v", value["screenshotProvider"])
	}
	if got := value["screenshotAttemptOrder"]; !reflect.DeepEqual(got, []any{"coreDevice", "axAudit"}) {
		t.Fatalf("attempt order = %#v", got)
	}
	if !reflect.DeepEqual(opened, []string{"dvt", "coreDevice"}) {
		t.Fatalf("probe opens = %v", opened)
	}
	if core.closes != 1 {
		t.Fatalf("core probe closes = %d", core.closes)
	}
}

func TestBackendWarmSucceedsWhenAllScreenshotProvidersAreUnavailable(t *testing.T) {
	opened := []string{}
	backend := &Backend{
		tunnel:             &CoreDeviceTunnelLease{},
		services:           map[string]*CoreDeviceService{coreDeviceServiceHID: {}},
		executorGeneration: 11,
		surfaceRevision:    "surface.test",
		openDVTScreenshot: func(string, time.Time) (reusableScreenshotProvider, error) {
			opened = append(opened, "dvt")
			return nil, errors.New("DVT unavailable")
		},
		openScreenshotService: func(time.Time) (screenshotCaptureService, error) {
			opened = append(opened, "coreDevice")
			return nil, errors.New("CoreDevice unavailable")
		},
		openAXAuditScreenshot: func(string, time.Time) (reusableScreenshotProvider, error) {
			opened = append(opened, "axAudit")
			return nil, errors.New("AXAudit unavailable")
		},
	}

	value, err := backend.Warm(time.Now().Add(time.Second))
	if err != nil {
		t.Fatal(err)
	}
	if value["screenshotProvider"] != "unavailable" {
		t.Fatalf("provider = %#v", value["screenshotProvider"])
	}
	if got := value["screenshotAttemptOrder"]; !reflect.DeepEqual(got, []any{}) {
		t.Fatalf("attempt order = %#v", got)
	}
	if !reflect.DeepEqual(opened, []string{"dvt", "coreDevice", "axAudit"}) {
		t.Fatalf("probe opens = %v", opened)
	}
}

func TestBackendRotateMatchesLegacyConfirmationContract(t *testing.T) {
	type observation struct {
		geometry map[string]any
		err      error
	}
	type testCase struct {
		current          string
		direction        string
		name             string
		observations     []observation
		response         string
		wantError        bool
		wantOrientation  string
		wantObservations int
		wantSampleCount  int64
	}
	geometry := func(orientation string) map[string]any {
		width, height := int64(1170), int64(2532)
		if orientation == "landscapeLeft" || orientation == "landscapeRight" {
			width, height = height, width
		}
		return map[string]any{"logicalHeight": height, "logicalWidth": width, "orientation": orientation}
	}
	tests := []testCase{
		{name: "request timeout", current: "portrait", direction: "left", wantError: true},
		{name: "portrait right", current: "portrait", direction: "right", response: "landscapeRight", observations: []observation{{geometry: geometry("landscapeRight")}}, wantOrientation: "landscapeRight", wantObservations: 1, wantSampleCount: 1},
		{name: "landscape right right", current: "landscapeRight", direction: "right", response: "portraitUpsideDown", observations: []observation{{geometry: geometry("portraitUpsideDown")}}, wantOrientation: "portraitUpsideDown", wantObservations: 1, wantSampleCount: 1},
		{name: "upside down right", current: "portraitUpsideDown", direction: "right", response: "landscapeLeft", observations: []observation{{geometry: geometry("landscapeLeft")}}, wantOrientation: "landscapeLeft", wantObservations: 1, wantSampleCount: 1},
		{name: "landscape left right", current: "landscapeLeft", direction: "right", response: "portrait", observations: []observation{{geometry: geometry("portrait")}}, wantOrientation: "portrait", wantObservations: 1, wantSampleCount: 1},
		{name: "portrait left", current: "portrait", direction: "left", response: "landscapeLeft", observations: []observation{{geometry: geometry("landscapeLeft")}}, wantOrientation: "landscapeLeft", wantObservations: 1, wantSampleCount: 1},
		{name: "landscape left left", current: "landscapeLeft", direction: "left", response: "portraitUpsideDown", observations: []observation{{geometry: geometry("portraitUpsideDown")}}, wantOrientation: "portraitUpsideDown", wantObservations: 1, wantSampleCount: 1},
		{name: "upside down left", current: "portraitUpsideDown", direction: "left", response: "landscapeRight", observations: []observation{{geometry: geometry("landscapeRight")}}, wantOrientation: "landscapeRight", wantObservations: 1, wantSampleCount: 1},
		{name: "landscape right left", current: "landscapeRight", direction: "left", response: "portrait", observations: []observation{{geometry: geometry("portrait")}}, wantOrientation: "portrait", wantObservations: 1, wantSampleCount: 1},
		{name: "unchanged", current: "portrait", direction: "right", response: "portrait", observations: []observation{{geometry: geometry("portrait")}, {geometry: geometry("portrait")}, {geometry: geometry("portrait")}}, wantOrientation: "portrait", wantObservations: 3, wantSampleCount: 3},
		{name: "stale geometry does not repeat rotate", current: "portrait", direction: "right", response: "landscapeRight", observations: []observation{{geometry: geometry("portrait")}, {geometry: geometry("portrait")}, {geometry: geometry("portrait")}}, wantOrientation: "portrait", wantObservations: 3, wantSampleCount: 3},
		{name: "confirm after retry", current: "portrait", direction: "right", response: "landscapeRight", observations: []observation{{geometry: geometry("portrait")}, {geometry: geometry("landscapeRight")}}, wantOrientation: "landscapeRight", wantObservations: 2, wantSampleCount: 2},
		{name: "confirm on last sample", current: "portrait", direction: "right", response: "landscapeRight", observations: []observation{{geometry: geometry("portrait")}, {geometry: geometry("portrait")}, {geometry: geometry("landscapeRight")}}, wantOrientation: "landscapeRight", wantObservations: 3, wantSampleCount: 3},
		{name: "mismatch", current: "portrait", direction: "right", response: "portraitUpsideDown", observations: []observation{{geometry: geometry("landscapeLeft")}, {geometry: geometry("landscapeLeft")}, {geometry: geometry("landscapeLeft")}}, wantOrientation: "landscapeLeft", wantObservations: 3, wantSampleCount: 3},
		{name: "bounded observer failures", current: "portrait", direction: "right", response: "landscapeRight", observations: []observation{{err: errors.New("observer timeout")}, {err: errors.New("observer timeout")}, {err: errors.New("observer timeout")}}, wantError: true, wantObservations: 3},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			requests := 0
			observations := 0
			waits := 0
			backend := &Backend{
				connectionEpoch: 3,
				tunnel:          &CoreDeviceTunnelLease{},
				services:        map[string]*CoreDeviceService{coreDeviceServiceOrientation: {}},
				orientationRequest: func(_ *CoreDeviceService, request map[string]any, _ time.Time) (map[string]any, error) {
					requests++
					rotate, _ := request["payload"].(map[string]any)["rotate"].(map[string]any)
					if rotate["_0"] != test.direction {
						t.Fatalf("requested direction = %#v", rotate)
					}
					if test.name == "request timeout" {
						return nil, errors.New("rotate timeout")
					}
					return map[string]any{"currentDeviceOrientation": test.response}, nil
				},
				orientationObserver: func(time.Time) (map[string]any, error) {
					if observations == len(test.observations) {
						t.Fatal("extra geometry observation")
					}
					result := test.observations[observations]
					observations++
					return result.geometry, result.err
				},
				orientationWait: func(time.Duration, time.Time) error {
					waits++
					return nil
				},
			}
			result, err := backend.rotate(map[string]any{
				"connectionEpoch": int64(3), "direction": test.direction, "geometryRevision": int64(9),
				"logicalHeight": int64(2532), "logicalWidth": int64(1170), "orientation": test.current,
			}, time.Now().Add(time.Second))
			if test.wantError {
				productErr, ok := err.(*ProductError)
				if !ok || productErr.Code != "outcomeUnknown" || !productErr.Committed || !productErr.OutcomeUnknown || productErr.Stage != "orientation" {
					t.Fatalf("error = %#v", err)
				}
			} else if err != nil || result["orientation"] != test.wantOrientation || result["geometrySampleCount"] != test.wantSampleCount {
				t.Fatalf("result=%#v err=%v", result, err)
			}
			if requests != 1 || observations != test.wantObservations || waits != test.wantObservations {
				t.Fatalf("requests=%d observations=%d waits=%d", requests, observations, waits)
			}
		})
	}
}

func TestBackendRotateRecoversFromStaleOrientationService(t *testing.T) {
	t.Run("reopens channel when preflight detects peer FIN or closed service before send", func(t *testing.T) {
		staleConn := &tcpConn{eof: true, state: tcpClosed}
		stale := &CoreDeviceService{remote: NewRemoteXPCConnection(staleConn)}
		fresh := &CoreDeviceService{}
		opens := 0
		sentTo := []*CoreDeviceService{}
		backend := &Backend{
			connectionEpoch: 3,
			tunnel:          &CoreDeviceTunnelLease{},
			services: map[string]*CoreDeviceService{
				coreDeviceServiceHID:         {},
				coreDeviceServiceOrientation: stale,
			},
			openOrientationService: func(time.Time) (*CoreDeviceService, error) {
				opens++
				return fresh, nil
			},
			orientationRequest: func(service *CoreDeviceService, request map[string]any, deadline time.Time) (map[string]any, error) {
				if service == stale {
					return service.RequestAndReceiveWithDeadline(request, deadline)
				}
				sentTo = append(sentTo, service)
				return map[string]any{"currentDeviceOrientation": "landscapeRight"}, nil
			},
			orientationObserver: func(time.Time) (map[string]any, error) {
				return map[string]any{"logicalWidth": int64(2388), "logicalHeight": int64(1668), "orientation": "landscapeRight"}, nil
			},
			orientationWait: func(time.Duration, time.Time) error { return nil },
		}
		result, err := backend.rotate(map[string]any{
			"connectionEpoch": int64(3), "direction": "right", "geometryRevision": int64(1),
			"logicalHeight": int64(2388), "logicalWidth": int64(1668), "orientation": "portrait",
		}, time.Now().Add(time.Second))
		if err != nil {
			t.Fatalf("rotate failed: %v", err)
		}
		if opens != 1 || len(sentTo) != 1 || sentTo[0] != fresh {
			t.Fatalf("opens=%d sentTo=%v", opens, sentTo)
		}
		if result["orientation"] != "landscapeRight" || result["visibleOrientationConfirmed"] != true {
			t.Fatalf("unexpected rotate result: %#v", result)
		}
		if backend.services[coreDeviceServiceOrientation] != fresh {
			t.Fatal("fresh orientation service was not cached")
		}
	})

	t.Run("invalidates broken channel after send without replay and recovers on next call", func(t *testing.T) {
		broken := &CoreDeviceService{}
		fresh := &CoreDeviceService{}
		opens := 0
		requests := 0
		backend := &Backend{
			connectionEpoch: 3,
			tunnel:          &CoreDeviceTunnelLease{},
			services: map[string]*CoreDeviceService{
				coreDeviceServiceHID:         {},
				coreDeviceServiceOrientation: broken,
			},
			openOrientationService: func(time.Time) (*CoreDeviceService, error) {
				opens++
				return fresh, nil
			},
			orientationRequest: func(service *CoreDeviceService, _ map[string]any, _ time.Time) (map[string]any, error) {
				requests++
				if service == broken {
					return nil, &invocationError{attempted: true, stage: "sendOrReceive", err: errors.New("EOF")}
				}
				return map[string]any{"currentDeviceOrientation": "landscapeRight"}, nil
			},
			orientationObserver: func(time.Time) (map[string]any, error) {
				return map[string]any{"logicalWidth": int64(2388), "logicalHeight": int64(1668), "orientation": "landscapeRight"}, nil
			},
			orientationWait: func(time.Duration, time.Time) error { return nil },
		}
		payload := map[string]any{
			"connectionEpoch": int64(3), "direction": "right", "geometryRevision": int64(1),
			"logicalHeight": int64(2388), "logicalWidth": int64(1668), "orientation": "portrait",
		}
		_, err := backend.rotate(payload, time.Now().Add(time.Second))
		productErr, ok := err.(*ProductError)
		if !ok || productErr.Code != "outcomeUnknown" || !productErr.Committed || !productErr.OutcomeUnknown || productErr.RetireGeneration {
			t.Fatalf("first rotate error = %#v", err)
		}
		if requests != 1 || opens != 0 {
			t.Fatalf("first rotate replayed or reopened: requests=%d opens=%d", requests, opens)
		}
		if _, cached := backend.services[coreDeviceServiceOrientation]; cached {
			t.Fatal("broken orientation service stayed in cache")
		}

		result, err := backend.rotate(payload, time.Now().Add(time.Second))
		if err != nil {
			t.Fatalf("second rotate failed: %v", err)
		}
		if opens != 1 || requests != 2 || result["orientation"] != "landscapeRight" {
			t.Fatalf("opens=%d requests=%d result=%#v", opens, requests, result)
		}
	})

	t.Run("invalidates channel on malformed orientation response", func(t *testing.T) {
		broken := &CoreDeviceService{}
		fresh := &CoreDeviceService{}
		opens := 0
		backend := &Backend{
			connectionEpoch: 3,
			tunnel:          &CoreDeviceTunnelLease{},
			services: map[string]*CoreDeviceService{
				coreDeviceServiceHID:         {},
				coreDeviceServiceOrientation: broken,
			},
			openOrientationService: func(time.Time) (*CoreDeviceService, error) {
				opens++
				return fresh, nil
			},
			orientationRequest: func(service *CoreDeviceService, _ map[string]any, _ time.Time) (map[string]any, error) {
				if service == broken {
					return map[string]any{"currentDeviceOrientation": "faceUp"}, nil
				}
				return map[string]any{"currentDeviceOrientation": "landscapeRight"}, nil
			},
			orientationObserver: func(time.Time) (map[string]any, error) {
				return map[string]any{"logicalWidth": int64(2388), "logicalHeight": int64(1668), "orientation": "landscapeRight"}, nil
			},
			orientationWait: func(time.Duration, time.Time) error { return nil },
		}
		payload := map[string]any{
			"connectionEpoch": int64(3), "direction": "right", "geometryRevision": int64(1),
			"logicalHeight": int64(2388), "logicalWidth": int64(1668), "orientation": "portrait",
		}
		if _, err := backend.rotate(payload, time.Now().Add(time.Second)); err == nil {
			t.Fatal("expected outcomeUnknown on malformed orientation response")
		}
		if _, cached := backend.services[coreDeviceServiceOrientation]; cached {
			t.Fatal("malformed orientation service stayed in cache")
		}
		if result, err := backend.rotate(payload, time.Now().Add(time.Second)); err != nil || opens != 1 || result["orientation"] != "landscapeRight" {
			t.Fatalf("recovery rotate failed: opens=%d result=%#v err=%v", opens, result, err)
		}
	})
}

func TestDisplayGeometryProjectionMatchesPythonPrimaryInternalContract(t *testing.T) {
	result, err := displayGeometryResult(map[string]any{
		"displays": []any{
			map[string]any{"primary": true, "external": true, "nativeSize": []any{int64(1920), int64(1080)}, "currentOrientation": "rot0"},
			map[string]any{"primary": true, "external": false, "nativeSize": []any{int64(1170), int64(2532)}, "currentOrientation": "rot90"},
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	if result["logicalWidth"] != int64(2532) || result["logicalHeight"] != int64(1170) || result["orientation"] != "landscapeRight" || result["resolvedRouteID"] != "coredevice.displayGeometry.query" {
		t.Fatalf("display projection = %#v", result)
	}

	valid := map[string]any{
		"displays": []any{map[string]any{"primary": true, "external": false, "nativeSize": []any{int64(1170), int64(2532)}, "currentOrientation": "rot0"}},
	}
	for name, response := range map[string]map[string]any{
		"missing primary": {"displays": []any{}},
		"duplicate primary": {"displays": []any{
			map[string]any{"primary": true, "external": false, "nativeSize": []any{int64(1), int64(1)}, "currentOrientation": "rot0"},
			map[string]any{"primary": true, "external": false, "nativeSize": []any{int64(1), int64(1)}, "currentOrientation": "rot0"},
		}},
		"invalid size":        {"displays": []any{map[string]any{"primary": true, "external": false, "nativeSize": []any{int64(0), int64(2532)}, "currentOrientation": "rot0"}}},
		"invalid orientation": {"displays": []any{map[string]any{"primary": true, "external": false, "nativeSize": []any{int64(1170), int64(2532)}, "currentOrientation": "faceUp"}}},
	} {
		t.Run(name, func(t *testing.T) {
			if _, err := displayGeometryResult(response); err == nil {
				t.Fatalf("accepted invalid response %#v", response)
			}
		})
	}
	if _, err := displayGeometryResult(valid); err != nil {
		t.Fatalf("valid portrait response rejected: %v", err)
	}
}

func TestDisplayGeometryProjectionComposesNativeOrientation(t *testing.T) {
	// iPad8,1 reports a landscape native panel (2388x1668) mounted at rot270.
	cases := []struct {
		name               string
		nativeSize         []any
		nativeOrientation  any
		currentOrientation string
		wantWidth          int64
		wantHeight         int64
		wantOrientation    string
	}{
		{name: "ipad rot270 landscapeLeft", nativeSize: []any{int64(2388), int64(1668)}, nativeOrientation: "rot270", currentOrientation: "rot0", wantWidth: 2388, wantHeight: 1668, wantOrientation: "landscapeLeft"},
		{name: "ipad rot270 portrait", nativeSize: []any{int64(2388), int64(1668)}, nativeOrientation: "rot270", currentOrientation: "rot90", wantWidth: 1668, wantHeight: 2388, wantOrientation: "portrait"},
		{name: "ipad rot270 landscapeRight", nativeSize: []any{int64(2388), int64(1668)}, nativeOrientation: "rot270", currentOrientation: "rot180", wantWidth: 2388, wantHeight: 1668, wantOrientation: "landscapeRight"},
		{name: "ipad rot270 portraitUpsideDown", nativeSize: []any{int64(2388), int64(1668)}, nativeOrientation: "rot270", currentOrientation: "rot270", wantWidth: 1668, wantHeight: 2388, wantOrientation: "portraitUpsideDown"},
		{name: "native rot90 landscapeRight", nativeSize: []any{int64(2388), int64(1668)}, nativeOrientation: "rot90", currentOrientation: "rot0", wantWidth: 2388, wantHeight: 1668, wantOrientation: "landscapeRight"},
		{name: "native rot90 portraitUpsideDown", nativeSize: []any{int64(2388), int64(1668)}, nativeOrientation: "rot90", currentOrientation: "rot90", wantWidth: 1668, wantHeight: 2388, wantOrientation: "portraitUpsideDown"},
		{name: "native rot90 landscapeLeft", nativeSize: []any{int64(2388), int64(1668)}, nativeOrientation: "rot90", currentOrientation: "rot180", wantWidth: 2388, wantHeight: 1668, wantOrientation: "landscapeLeft"},
		{name: "native rot90 portrait", nativeSize: []any{int64(2388), int64(1668)}, nativeOrientation: "rot90", currentOrientation: "rot270", wantWidth: 1668, wantHeight: 2388, wantOrientation: "portrait"},
		{name: "native rot180 portraitUpsideDown", nativeSize: []any{int64(1170), int64(2532)}, nativeOrientation: "rot180", currentOrientation: "rot0", wantWidth: 1170, wantHeight: 2532, wantOrientation: "portraitUpsideDown"},
		{name: "native rot180 portrait", nativeSize: []any{int64(1170), int64(2532)}, nativeOrientation: "rot180", currentOrientation: "rot180", wantWidth: 1170, wantHeight: 2532, wantOrientation: "portrait"},
		{name: "iphone explicit rot0 landscapeLeft", nativeSize: []any{int64(1170), int64(2532)}, nativeOrientation: "rot0", currentOrientation: "rot270", wantWidth: 2532, wantHeight: 1170, wantOrientation: "landscapeLeft"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			result, err := displayGeometryResult(map[string]any{
				"displays": []any{map[string]any{
					"primary":            true,
					"external":           false,
					"nativeSize":         tc.nativeSize,
					"nativeOrientation":  tc.nativeOrientation,
					"currentOrientation": tc.currentOrientation,
				}},
			})
			if err != nil {
				t.Fatalf("displayGeometryResult failed: %v", err)
			}
			if result["logicalWidth"] != tc.wantWidth || result["logicalHeight"] != tc.wantHeight || result["orientation"] != tc.wantOrientation {
				t.Fatalf("got %#v, want %dx%d %s", result, tc.wantWidth, tc.wantHeight, tc.wantOrientation)
			}
		})
	}

	for name, display := range map[string]map[string]any{
		"invalid nativeOrientation string": {"primary": true, "external": false, "nativeSize": []any{int64(2388), int64(1668)}, "nativeOrientation": "faceUp", "currentOrientation": "rot0"},
		"invalid nativeOrientation type":   {"primary": true, "external": false, "nativeSize": []any{int64(2388), int64(1668)}, "nativeOrientation": int64(270), "currentOrientation": "rot0"},
		"landscape nativeSize with rot0":   {"primary": true, "external": false, "nativeSize": []any{int64(2388), int64(1668)}, "nativeOrientation": "rot0", "currentOrientation": "rot0"},
		"landscape nativeSize missing rot": {"primary": true, "external": false, "nativeSize": []any{int64(2388), int64(1668)}, "currentOrientation": "rot0"},
		"portrait nativeSize with rot270":  {"primary": true, "external": false, "nativeSize": []any{int64(1170), int64(2532)}, "nativeOrientation": "rot270", "currentOrientation": "rot0"},
	} {
		t.Run(name, func(t *testing.T) {
			if _, err := displayGeometryResult(map[string]any{"displays": []any{display}}); err == nil {
				t.Fatalf("accepted inconsistent display %#v", display)
			}
		})
	}
}

func TestDisplayGeometryReopensServiceOnceAfterInvocationFailure(t *testing.T) {
	first := &CoreDeviceService{}
	second := &CoreDeviceService{}
	opens := 0
	invocations := 0
	backend := &Backend{
		services: make(map[string]*CoreDeviceService),
		openDisplayGeometryService: func(time.Time) (*CoreDeviceService, error) {
			opens++
			if opens == 1 {
				return first, nil
			}
			if opens == 2 {
				return second, nil
			}
			return nil, errors.New("unexpected display service open")
		},
		invokeDisplayGeometry: func(service *CoreDeviceService, _ time.Time) (map[string]any, error) {
			invocations++
			if service == first {
				return nil, errors.New("stale device-info service")
			}
			if service != second {
				return nil, errors.New("unexpected display service")
			}
			return map[string]any{
				"displays": []any{map[string]any{
					"currentOrientation": "rot0",
					"external":           false,
					"nativeSize":         []any{int64(1170), int64(2532)},
					"primary":            true,
				}},
			}, nil
		},
	}

	result, err := backend.displayGeometry(time.Now().Add(time.Second))

	if err != nil {
		t.Fatal(err)
	}
	if opens != 2 || invocations != 2 {
		t.Fatalf("opens=%d invocations=%d", opens, invocations)
	}
	if !first.closed || !second.closed {
		t.Fatalf("service close state first=%t second=%t", first.closed, second.closed)
	}
	if result["resolvedRouteID"] != "coredevice.displayGeometry.query" {
		t.Fatalf("display result = %#v", result)
	}
}

func TestDisplayGeometryOpensAndClosesFreshServiceForEveryQuery(t *testing.T) {
	first := &CoreDeviceService{}
	second := &CoreDeviceService{}
	services := []*CoreDeviceService{first, second}
	opens := 0
	invocations := 0
	backend := &Backend{
		openDisplayGeometryService: func(time.Time) (*CoreDeviceService, error) {
			if opens >= len(services) {
				return nil, errors.New("unexpected display service open")
			}
			service := services[opens]
			opens++
			return service, nil
		},
		invokeDisplayGeometry: func(service *CoreDeviceService, _ time.Time) (map[string]any, error) {
			invocations++
			if service != first && service != second {
				return nil, errors.New("unexpected display service")
			}
			return map[string]any{
				"displays": []any{map[string]any{
					"currentOrientation": "rot0",
					"external":           false,
					"nativeSize":         []any{int64(1170), int64(2532)},
					"primary":            true,
				}},
			}, nil
		},
	}

	for range 2 {
		if _, err := backend.displayGeometry(time.Now().Add(time.Second)); err != nil {
			t.Fatal(err)
		}
	}
	if opens != 2 || invocations != 2 {
		t.Fatalf("opens=%d invocations=%d", opens, invocations)
	}
	if !first.closed || !second.closed {
		t.Fatalf("service close state first=%t second=%t", first.closed, second.closed)
	}
}

func TestBackendExecuteMatchesLegacyModernRouteTranscript(t *testing.T) {
	openPasteboardService, verifyPasteboardSessions := newPasteboardSessionOpener(t, []pasteboardSessionExpectation{
		{command: "SET", text: "你好"},
		{command: "PULL", text: "你好"},
		{command: "SET", text: ""},
		{command: "PULL", text: ""},
	})

	launchClient, launchServer := net.Pipe()
	defer launchClient.Close()
	launchResult := make(chan error, 1)
	go func() {
		defer launchServer.Close()
		frame, err := ReadHTTP2Frame(launchServer, RemoteXPCMaxFrame)
		if err != nil {
			launchResult <- err
			return
		}
		wrapper, err := DecodeXPCWrapper(frame.Payload, RemoteXPCMaxMessage)
		if err != nil {
			launchResult <- err
			return
		}
		request, ok := wrapper.Payload.(map[string]any)
		input, ok := request["CoreDevice.input"].(map[string]any)
		specifier, ok := input["applicationSpecifier"].(map[string]any)
		bundle, ok := specifier["bundleIdentifier"].(map[string]any)
		if !ok || bundle["_0"] != "com.example.App" {
			launchResult <- fmt.Errorf("launch request = %#v", wrapper.Payload)
			return
		}
		payload, err := EncodeXPCWrapper(map[string]any{"CoreDevice.output": map[string]any{}}, 0, false)
		if err != nil {
			launchResult <- err
			return
		}
		raw, err := (HTTP2Frame{Type: HTTP2Data, StreamID: 1, Payload: payload}).Encode()
		if err != nil {
			launchResult <- err
			return
		}
		_, err = launchServer.Write(raw)
		launchResult <- err
	}()

	hid := &CoreDeviceService{remote: NewRemoteXPCConnection(&deadlineRecordingConn{})}
	appControl := &CoreDeviceService{remote: NewRemoteXPCConnection(launchClient)}
	orientationRequests := 0
	backend := &Backend{
		connectionEpoch: 3,
		tunnel:          &CoreDeviceTunnelLease{},
		services: map[string]*CoreDeviceService{
			coreDeviceServiceAppControl:  appControl,
			coreDeviceServiceHID:         hid,
			coreDeviceServiceOrientation: {},
		},
		openKeyboardService:   func(time.Time) (uint64, error) { return 17, nil },
		waitKeyboardReadiness: func(time.Duration, time.Time) error { return nil },
		openPasteboardService: openPasteboardService,
		orientationRequest: func(_ *CoreDeviceService, request map[string]any, _ time.Time) (map[string]any, error) {
			orientationRequests++
			payload, ok := request["payload"].(map[string]any)
			rotate, ok := payload["rotate"].(map[string]any)
			if !ok || rotate["_0"] != "left" {
				return nil, fmt.Errorf("orientation request = %#v", request)
			}
			return map[string]any{"currentDeviceOrientation": "landscapeLeft"}, nil
		},
		orientationObserver: func(time.Time) (map[string]any, error) {
			return map[string]any{"logicalHeight": int64(1170), "logicalWidth": int64(2532), "orientation": "landscapeLeft"}, nil
		},
		orientationWait: func(time.Duration, time.Time) error { return nil },
	}
	execute := func(route string, payload map[string]any) (map[string]any, error) {
		return backend.Execute(protocol.Message{Payload: map[string]any{"executorOperationID": route, "backendPayload": payload}})
	}
	rotated, err := execute("coredevice.orientation.rotate", map[string]any{
		"connectionEpoch": int64(3), "direction": "left", "geometryRevision": int64(9),
		"logicalHeight": int64(2532), "logicalWidth": int64(1170), "orientation": "portrait",
	})
	if err != nil || rotated["orientation"] != "landscapeLeft" || rotated["geometryRevision"] != uint64(10) || !rotated["visibleOrientationConfirmed"].(bool) {
		t.Fatalf("orientation result=%#v err=%v", rotated, err)
	}
	for _, text := range []string{"你好", ""} {
		result, err := execute("coredevice.pasteboardSetAndPaste", map[string]any{"text": text})
		if err != nil || result["disposition"] != "pasteDispatched" || result["textByteCount"] != int64(len([]byte(text))) {
			t.Fatalf("pasteboard result=%#v err=%v", result, err)
		}
	}
	launched, err := execute("coredevice.appLaunch", map[string]any{"bundleID": "com.example.App"})
	if err != nil || launched["disposition"] != "launchRequested" || launched["bundleID"] != "com.example.App" {
		t.Fatalf("launch result=%#v err=%v", launched, err)
	}
	if orientationRequests != 1 || hid.remote.nextMessage[1] != 13 {
		t.Fatalf("orientation requests=%d next HID request ID=%d", orientationRequests, hid.remote.nextMessage[1])
	}
	verifyPasteboardSessions()
	if err := <-launchResult; err != nil {
		t.Fatal(err)
	}
}

func TestBackendDispatchesPersonalizedRequestBeforeCoreDeviceWarmIO(t *testing.T) {
	backend, err := NewBackendForRuntime(9, 11, "device", 4, testServiceNames())
	if err != nil {
		t.Fatal(err)
	}
	personalized := &fakeBackendPersonalizedSupport{result: map[string]any{"mounted": false}}
	backend.personalized = personalized
	warmCalls := 0
	coordinator, err := NewCoordinator(9, "device", func(context.Context, string) (TunnelLease, error) {
		warmCalls++
		return nil, errors.New("unexpected CoreDevice warm")
	}, 11, testServiceNames())
	if err != nil {
		t.Fatal(err)
	}
	if err := coordinator.Attach(4); err != nil {
		t.Fatal(err)
	}
	backend.coordinator = coordinator

	payload := map[string]any{"catalogRevision": "catalog.personalized.test", "operation": "queryMounted"}
	result, err := backend.Execute(protocol.Message{Payload: map[string]any{
		"executorOperationID": "coredevice.personalizedDeveloperSupport",
		"backendPayload":      payload,
	}})
	if err != nil {
		t.Fatal(err)
	}
	if result["mounted"] != false || warmCalls != 0 {
		t.Fatalf("result = %#v, warm calls = %d", result, warmCalls)
	}
	if personalized.rawUDID != "device" || personalized.connectionEpoch != 4 || personalized.payload["catalogRevision"] != "catalog.personalized.test" {
		t.Fatalf("personalized dispatch = %#v", personalized)
	}
	if err := backend.Close(); err != nil {
		t.Fatal(err)
	}
	if !personalized.closed {
		t.Fatal("backend close did not close personalized support")
	}
}

func TestBackendQueriesMountedPersonalizedSupportWithoutCatalogBeforeCoreDeviceWarmIO(t *testing.T) {
	backend, err := NewBackendForRuntime(9, 11, "device", 4, testServiceNames())
	if err != nil {
		t.Fatal(err)
	}
	personalized := &fakeBackendPersonalizedSupport{
		queryResult: map[string]any{
			"mounted":    true,
			"provenance": "mountedUnknownUnverified",
		},
	}
	backend.personalized = personalized
	warmCalls := 0
	coordinator, err := NewCoordinator(9, "device", func(context.Context, string) (TunnelLease, error) {
		warmCalls++
		return nil, errors.New("unexpected CoreDevice warm")
	}, 11, testServiceNames())
	if err != nil {
		t.Fatal(err)
	}
	if err := coordinator.Attach(4); err != nil {
		t.Fatal(err)
	}
	backend.coordinator = coordinator

	result, err := backend.Execute(protocol.Message{Payload: map[string]any{
		"executorOperationID": "coredevice.developerSupport.queryMounted",
		"backendPayload":      map[string]any{"operation": "queryMounted"},
	}})
	if err != nil {
		t.Fatal(err)
	}
	if result["mounted"] != true || result["provenance"] != "mountedUnknownUnverified" || warmCalls != 0 {
		t.Fatalf("result = %#v, warm calls = %d", result, warmCalls)
	}
	if personalized.queryRawUDID != "device" || personalized.queryCalls != 1 {
		t.Fatalf("mounted query = %#v", personalized)
	}
	if err := backend.Close(); err != nil {
		t.Fatal(err)
	}
	if !personalized.closed {
		t.Fatal("backend close did not close personalized support")
	}
}

func TestBackendRequestDeadlineExtendsPersonalizedPreparation(t *testing.T) {
	now := time.Unix(1_700_000_000, 123)
	for _, test := range []struct {
		route   string
		timeout time.Duration
	}{
		{route: "coredevice.button.home", timeout: 60 * time.Second},
		{route: "coredevice.developerSupport.requestTSS", timeout: 5 * time.Minute},
		{route: "coredevice.developerSupport.mount", timeout: 5 * time.Minute},
	} {
		if got, want := backendRequestDeadline(test.route, now), now.Add(test.timeout); !got.Equal(want) {
			t.Fatalf("deadline for %s = %s, want %s", test.route, got, want)
		}
	}
}

type fakeBackendPersonalizedSupport struct {
	rawUDID         string
	connectionEpoch uint64
	payload         map[string]any
	deadline        time.Time
	result          map[string]any
	err             error
	queryCalls      int
	queryDeadline   time.Time
	queryErr        error
	queryRawUDID    string
	queryResult     map[string]any
	closed          bool
}

func (support *fakeBackendPersonalizedSupport) QueryMounted(rawUDID string, deadline time.Time) (map[string]any, error) {
	support.queryCalls++
	support.queryRawUDID = rawUDID
	support.queryDeadline = deadline
	return support.queryResult, support.queryErr
}

func (support *fakeBackendPersonalizedSupport) Execute(rawUDID string, connectionEpoch uint64, payload map[string]any, deadline time.Time) (map[string]any, error) {
	support.rawUDID = rawUDID
	support.connectionEpoch = connectionEpoch
	support.payload = payload
	support.deadline = deadline
	return support.result, support.err
}

func (support *fakeBackendPersonalizedSupport) Close() {
	support.closed = true
}

func TestLaunchEnvironmentReachesCoreDeviceRequest(t *testing.T) {
	for _, environment := range []map[string]any{nil, {"APP_ENV": "testing", "EMPTY": "", "MESSAGE": "你好 hello=a=b"}} {
		client, server := net.Pipe()
		done := make(chan error, 1)
		go func() {
			defer server.Close()
			frame, err := ReadHTTP2Frame(server, RemoteXPCMaxFrame)
			if err != nil {
				done <- err
				return
			}
			wrapper, err := DecodeXPCWrapper(frame.Payload, RemoteXPCMaxMessage)
			if err != nil {
				done <- err
				return
			}
			request := wrapper.Payload.(map[string]any)
			input := request["CoreDevice.input"].(map[string]any)
			options := input["options"].(map[string]any)
			expected := environment
			if expected == nil {
				expected = map[string]any{}
			}
			if !reflect.DeepEqual(options["environmentVariables"], expected) || options["terminateExisting"] != true {
				done <- errors.New("CoreDevice environment or terminateExisting changed")
				return
			}
			payload, err := EncodeXPCWrapper(map[string]any{"CoreDevice.output": map[string]any{}}, 0, false)
			if err != nil {
				done <- err
				return
			}
			raw, err := (HTTP2Frame{Type: HTTP2Data, StreamID: 1, Payload: payload}).Encode()
			if err == nil {
				_, err = server.Write(raw)
			}
			done <- err
		}()
		backend := &Backend{tunnel: &CoreDeviceTunnelLease{}, services: map[string]*CoreDeviceService{
			coreDeviceServiceAppControl: {remote: NewRemoteXPCConnection(client)},
		}}
		payload := map[string]any{"bundleID": "com.example.App"}
		if environment != nil {
			payload["environment"] = environment
		}
		result, err := backend.launch(payload, time.Now().Add(time.Second))
		client.Close()
		serverErr := <-done
		if err != nil || serverErr != nil {
			t.Fatalf("launch error=%v service=%v", err, serverErr)
		}
		if _, present := result["environment"]; present {
			t.Fatal("environment leaked in result")
		}
	}
}

func TestInvalidLaunchEnvironmentFailsBeforeTunnelOpen(t *testing.T) {
	backend := &Backend{}
	for _, raw := range []any{nil, "private-test-value", map[string]any{"BAD-NAME": "private-test-value"}, map[string]any{"A": 1}, map[string]any{"A": "private-test-value\x00"}} {
		_, err := backend.Execute(protocol.Message{Payload: map[string]any{
			"executorOperationID": "coredevice.appLaunch",
			"backendPayload":      map[string]any{"bundleID": "com.example.App", "environment": raw},
		}})
		var failure *ProductError
		if !errors.As(err, &failure) || failure.Code != "invalidArgument" || failure.Stage != "requestValidation" {
			t.Fatalf("invalid environment reached tunnel: %v", err)
		}
	}
}
