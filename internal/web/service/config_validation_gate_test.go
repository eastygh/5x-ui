package service

import (
	"testing"

	"github.com/mhsanaei/3x-ui/v3/internal/database/model"
)

// TestApplyHotConfig_SkipsWhenValidationDisabled: with XUI_SKIP_CONFIG_VALIDATION
// the embedded loader must not serialize anything for the running core — a
// routing-only save then restarts instead of failing mid hot apply.
func TestApplyHotConfig_SkipsWhenValidationDisabled(t *testing.T) {
	t.Setenv("XUI_SKIP_CONFIG_VALIDATION", "true")
	var failure hotApplyFailure
	outcome, err := (&XrayService{}).applyHotConfig(nil, nil, &failure)
	if err != nil {
		t.Fatalf("applyHotConfig: %v", err)
	}
	if outcome != hotUnsupported {
		t.Fatalf("applyHotConfig outcome = %v, want %v (restart)", outcome, hotUnsupported)
	}
}

// TestNormalizeVlessFallbacks_SkipsWhenValidationDisabled: fallback shapes the
// vendored loader refuses are the custom core's call when the flag is set.
func TestNormalizeVlessFallbacks_SkipsWhenValidationDisabled(t *testing.T) {
	inbound := &model.Inbound{
		Protocol: model.VLESS,
		Settings: `{"fallbacks":[{"dest":8080,"path":"nope"}]}`,
	}
	if err := normalizeVlessFallbacks(inbound); err == nil {
		t.Fatal("expected the bad fallback path to be rejected without the flag")
	}
	t.Setenv("XUI_SKIP_CONFIG_VALIDATION", "true")
	if err := normalizeVlessFallbacks(inbound); err != nil {
		t.Fatalf("flag must skip embedded fallback validation, got: %v", err)
	}
}
