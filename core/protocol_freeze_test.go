package core

import (
	"encoding/json"
	"testing"
)

func TestCoreProtocolEnvelopeKeepsArgumentsAndResultsStructured(t *testing.T) {
	callData, err := json.Marshal(MethodCall{
		ID:        "request-1",
		Method:    getProxiesMethod,
		Arguments: json.RawMessage("{}"),
	})
	if err != nil {
		t.Fatal(err)
	}
	var callFields map[string]json.RawMessage
	if err := json.Unmarshal(callData, &callFields); err != nil {
		t.Fatal(err)
	}
	if got := string(callFields["arguments"]); got != "{}" {
		t.Fatalf("arguments = %s, want an object without double encoding", got)
	}

	responseData, err := json.Marshal(MethodResponse{
		ID:     "request-1",
		Result: map[string]any{"ok": true},
	})
	if err != nil {
		t.Fatal(err)
	}
	var responseFields map[string]json.RawMessage
	if err := json.Unmarshal(responseData, &responseFields); err != nil {
		t.Fatal(err)
	}
	wantResult, _ := json.Marshal(map[string]any{"ok": true})
	if got := string(responseFields["result"]); got != string(wantResult) {
		t.Fatalf("result = %s, want a structured object", got)
	}
}

func TestCoreMessageEnvelopeKeepsEventDataStructured(t *testing.T) {
	data, err := json.Marshal(Message{
		Type: LogMessage,
		Data: map[string]any{"message": "ready"},
	})
	if err != nil {
		t.Fatal(err)
	}
	var fields map[string]json.RawMessage
	if err := json.Unmarshal(data, &fields); err != nil {
		t.Fatal(err)
	}
	wantData, _ := json.Marshal(map[string]any{"message": "ready"})
	if got := string(fields["data"]); got != string(wantData) {
		t.Fatalf("data = %s, want a structured event payload", got)
	}
}
