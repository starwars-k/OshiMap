package handler

import "testing"

func TestAutopilotGateRequiresExplicitApprovalAndConfidence(t *testing.T) {
	tests := []struct {
		name       string
		confidence float64
		sourceType string
		mode       string
		want       bool
	}{
		{"approved autopilot candidate", autoApprovalThreshold, "ai_autopilot", "ai_auto", true},
		{"user request remains manual", 1, "user_request", "manual", false},
		{"autopilot without explicit gate", 1, "ai_autopilot", "manual", false},
		{"low confidence candidate", autoApprovalThreshold - 0.01, "ai_autopilot", "ai_auto", false},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := autopilotGatePassed(tt.confidence, tt.sourceType, tt.mode); got != tt.want {
				t.Fatalf("autopilotGatePassed() = %v, want %v", got, tt.want)
			}
		})
	}
}

func TestSuggestionConfidenceRejectsInvalidValues(t *testing.T) {
	if got := suggestionConfidence(suggestionRequest{
		TargetType:    "profile",
		FieldName:     "official_url",
		ProposedValue: "not-a-url",
		SourceURL:     "https://example.com/source",
		Reason:        "verified source",
	}); got >= autoApprovalThreshold {
		t.Fatalf("invalid suggested value confidence = %v, want below gate", got)
	}
}
