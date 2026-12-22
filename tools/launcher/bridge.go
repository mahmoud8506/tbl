package main

// The bridge: the desktop launcher owns a real SQLite file (tbl.db) next to
// the exe, and the web app talks to it over this small JSON API. When the app
// runs without the launcher (plain browser or phone) it falls back to its own
// local database.

import (
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"strings"

	_ "modernc.org/sqlite"
)

type bridge struct {
	db   *sql.DB
	path string
}

type sqlRequest struct {
	SQL  string `json:"sql"`
	Args []any  `json:"args"`
}

type sqlResponse struct {
	Rows          []map[string]any `json:"rows"`
	LastInsertID  int64            `json:"last_insert_id"`
	RowsAffected  int64            `json:"rows_affected"`
	Error         string           `json:"error,omitempty"`
}

// decodeArg turns the JSON wire form into something the driver accepts.
// Byte values arrive as {"$b64": "..."} so blobs survive the trip.
func decodeArg(v any) any {
	if m, ok := v.(map[string]any); ok {
		if b, ok := m["$b64"].(string); ok {
			raw, err := base64.StdEncoding.DecodeString(b)
			if err == nil {
				return raw
			}
		}
	}
	return v
}

func encodeValue(v any) any {
	switch t := v.(type) {
	case []byte:
		return map[string]any{"$b64": base64.StdEncoding.EncodeToString(t)}
	default:
		return v
	}
}

func newBridge(dir string) (*bridge, error) {
	path := filepath.Join(dir, "tbl.db")
	db, err := sql.Open("sqlite", path+"?_pragma=foreign_keys(1)&_pragma=busy_timeout(5000)")
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(1)
	if err := db.Ping(); err != nil {
		return nil, err
	}
	return &bridge{db: db, path: path}, nil
}

func (b *bridge) handleInfo(w http.ResponseWriter, r *http.Request) {
	info := map[string]any{"path": b.path, "exists": false, "size": 0}
	if st, err := os.Stat(b.path); err == nil {
		info["exists"] = true
		info["size"] = st.Size()
	}
	writeJSON(w, info)
}

func (b *bridge) handleSQL(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "POST only", http.StatusMethodNotAllowed)
		return
	}
	var req sqlRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, sqlResponse{Error: "bad request: " + err.Error()})
		return
	}
	args := make([]any, 0, len(req.Args))
	for _, a := range req.Args {
		args = append(args, decodeArg(a))
	}
	stmt := strings.TrimSpace(req.SQL)
	lower := strings.ToLower(stmt)
	isQuery := strings.HasPrefix(lower, "select") || strings.HasPrefix(lower, "pragma") ||
		strings.HasPrefix(lower, "with") || strings.Contains(lower, "returning")

	if isQuery {
		rows, err := b.db.Query(stmt, args...)
		if err != nil {
			writeJSON(w, sqlResponse{Error: err.Error()})
			return
		}
		defer rows.Close()
		cols, _ := rows.Columns()
		out := []map[string]any{}
		for rows.Next() {
			vals := make([]any, len(cols))
			ptrs := make([]any, len(cols))
			for i := range vals {
				ptrs[i] = &vals[i]
			}
			if err := rows.Scan(ptrs...); err != nil {
				writeJSON(w, sqlResponse{Error: err.Error()})
				return
			}
			row := map[string]any{}
			for i, c := range cols {
				row[c] = encodeValue(vals[i])
			}
			out = append(out, row)
		}
		writeJSON(w, sqlResponse{Rows: out})
		return
	}

	res, err := b.db.Exec(stmt, args...)
	if err != nil {
		writeJSON(w, sqlResponse{Error: err.Error()})
		return
	}
	id, _ := res.LastInsertId()
	n, _ := res.RowsAffected()
	writeJSON(w, sqlResponse{Rows: []map[string]any{}, LastInsertID: id, RowsAffected: n})
}

func writeJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(v)
}

// apiHandler wraps the static file handler with the database bridge.
func apiHandler(static http.Handler, b *bridge) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.URL.Path == "/api/ping":
			writeJSON(w, map[string]any{"app": "tbl", "bridge": true, "db": b.path})
		case r.URL.Path == "/api/db/info":
			b.handleInfo(w, r)
		case r.URL.Path == "/api/sql":
			b.handleSQL(w, r)
		default:
			static.ServeHTTP(w, r)
		}
	})
}

func dbDir() string {
	exe, err := os.Executable()
	if err != nil {
		return "."
	}
	return filepath.Dir(exe)
}

func openBridge() (*bridge, error) {
	b, err := newBridge(dbDir())
	if err != nil {
		return nil, fmt.Errorf("cannot open tbl.db: %w", err)
	}
	return b, nil
}
