package service

import (
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"

	"github.com/mhsanaei/3x-ui/v3/internal/database/dbtest"
)

func TestFilterXrayVersions(t *testing.T) {
	releases := []Release{
		{TagName: "v26.6.26"},
		{TagName: "v26.6.27"},
		{TagName: "26.7.1"},
		{TagName: "v1.0.6"},
		{TagName: "vX"},
		{TagName: "26.6"},
	}
	for _, tc := range []struct {
		name    string
		min     string
		want    string // comma-joined; "none" means empty
		wantErr string
	}{
		{"default floor", "26.6.27", "v26.6.27,26.7.1", ""},
		{"fork versions unlocked", "0.0.0", "v26.6.26,v26.6.27,26.7.1,v1.0.6", ""},
		{"exact fork tag", "1.0.6", "v26.6.26,v26.6.27,26.7.1,v1.0.6", ""},
		{"invalid minimum", "abc", "none", "want x.y.z"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := filterXrayVersions(releases, tc.min)
			if tc.wantErr == "" && err != nil {
				t.Fatalf("filterXrayVersions: %v", err)
			}
			if tc.wantErr != "" && (err == nil || !strings.Contains(err.Error(), tc.wantErr)) {
				t.Fatalf("filterXrayVersions error = %v, want %q", err, tc.wantErr)
			}
			want := []string{}
			if tc.want != "none" {
				want = strings.Split(tc.want, ",")
			}
			if strings.Join(got, ",") != strings.Join(want, ",") {
				t.Fatalf("filterXrayVersions = %v, want %v", got, want)
			}
		})
	}
}

// TestGetXrayVersionsEnvOverrides drives the env knobs through the real
// endpoint: XUI_XRAY_MIN_VERSION unlocks fork tags hidden by the default floor,
// and XUI_XRAY_RELEASES_URL beats the (test-stubbed) default URL.
func TestGetXrayVersionsEnvOverrides(t *testing.T) {
	serve := func(tag string) (*httptest.Server, *int) {
		hits := new(int)
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path == "/releases" {
				*hits++
				_, _ = w.Write([]byte(`[{"tag_name":"` + tag + `"}]`))
				return
			}
			http.NotFound(w, r)
		}))
		t.Cleanup(srv.Close)
		return srv, hits
	}

	for _, tc := range []struct {
		name   string
		minEnv string
		envURL bool
		want   string // comma-joined; "none" means empty
	}{
		{"fork tags hidden by the default floor", "", false, "none"},
		{"XUI_XRAY_MIN_VERSION unlocks fork tags", "0.0.0", false, "v1.0.6"},
		{"XUI_XRAY_RELEASES_URL beats the default", "0.0.0", true, "v1.0.6"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			dbDir := t.TempDir()
			t.Setenv("XUI_DB_FOLDER", dbDir)
			dbtest.InitDB(t, filepath.Join(dbDir, "x-ui.db"))

			if tc.minEnv != "" {
				t.Setenv("XUI_XRAY_MIN_VERSION", tc.minEnv)
			}

			defaultSrv, defaultHits := serve("v1.0.6")
			var envSrv *httptest.Server
			var envHits *int
			if tc.envURL {
				envSrv, envHits = serve("v1.0.6")
				t.Setenv("XUI_XRAY_RELEASES_URL", envSrv.URL+"/releases")
			}
			releases, download := xrayReleasesURL, xrayDownloadURL
			xrayReleasesURL, xrayDownloadURL = defaultSrv.URL+"/releases", defaultSrv.URL+"/download"
			t.Cleanup(func() { xrayReleasesURL, xrayDownloadURL = releases, download })

			got, err := (&ServerService{}).GetXrayVersions()
			if err != nil {
				t.Fatalf("GetXrayVersions: %v", err)
			}
			want := []string{}
			if tc.want != "none" {
				want = strings.Split(tc.want, ",")
			}
			if strings.Join(got, ",") != strings.Join(want, ",") {
				t.Fatalf("GetXrayVersions = %v, want %v", got, want)
			}
			if tc.envURL {
				if *envHits != 1 || *defaultHits != 0 {
					t.Fatalf("env URL must serve the request (env hits %d, default hits %d)", *envHits, *defaultHits)
				}
			} else if *defaultHits != 1 {
				t.Fatalf("default URL must serve the request, hits %d", *defaultHits)
			}
		})
	}
}
