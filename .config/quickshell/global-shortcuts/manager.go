package main

import (
	"encoding/json"
	"errors"
	"io"
	"log"
	"slices"
	"strconv"
	"strings"
	"sync"
)

var (
	errDenied        = errors.New("global shortcuts request denied")
	errUnknownPrompt = errors.New("unknown or expired prompt")
)

type Shortcut struct {
	ID          string `json:"id"`
	Description string `json:"description,omitempty"`
	// Plus-joined form shown and edited by the dialog, e.g. Super+Shift+a.
	Triggers  []string `json:"triggers"`
	Preferred []string `json:"preferred,omitempty"`
}

type App struct {
	ID        string     `json:"id"`
	Shortcuts []Shortcut `json:"shortcuts"`
}

type Prompt struct {
	Token     string     `json:"token"`
	Kind      string     `json:"kind"`
	AppID     string     `json:"appId"`
	Shortcuts []Shortcut `json:"shortcuts"`
}

type TriggerEdit struct {
	ID       string   `json:"id"`
	Triggers []string `json:"triggers"`
}

type pendingPrompt struct {
	prompt Prompt
	answer chan []Shortcut
}

type Manager struct {
	mu        sync.Mutex
	path      string
	apps      []App
	pending   []*pendingPrompt
	lastToken uint64

	outMu sync.Mutex
	out   io.Writer
}

func newManager(path string, out io.Writer) *Manager {
	apps, err := loadApps(path)
	if err != nil {
		log.Printf("shortcut store unreadable, starting empty: %v", err)
	}
	return &Manager{path: path, apps: apps, out: out}
}

// Blocks until the dialog answers, so the portal's D-Bus call stays open meanwhile.
func (m *Manager) Bind(appID string, requested []Shortcut) ([]Shortcut, error) {
	m.mu.Lock()
	offer, hasNew := mergeRequested(m.shortcutsLocked(appID), requested)
	m.mu.Unlock()

	if hasNew {
		return m.ask("bind", appID, offer)
	}
	m.remember(appID, offer)
	return offer, nil
}

func (m *Manager) Configure(appID string) ([]Shortcut, error) {
	m.mu.Lock()
	saved := slices.Clone(m.shortcutsLocked(appID))
	m.mu.Unlock()
	if len(saved) == 0 {
		return nil, nil
	}
	return m.ask("configure", appID, saved)
}

func (m *Manager) Submit(token string, edits []TriggerEdit) error {
	m.mu.Lock()
	pending := m.takePendingLocked(token)
	if pending == nil {
		m.mu.Unlock()
		return errUnknownPrompt
	}
	shortcuts := applyEdits(pending.prompt.Shortcuts, edits)
	m.setShortcutsLocked(pending.prompt.AppID, shortcuts)
	m.persistLocked()
	m.mu.Unlock()

	pending.answer <- shortcuts
	m.publish()
	return nil
}

func (m *Manager) Cancel(token string) error {
	m.mu.Lock()
	pending := m.takePendingLocked(token)
	m.mu.Unlock()
	if pending == nil {
		return errUnknownPrompt
	}

	close(pending.answer)
	m.publish()
	return nil
}

func (m *Manager) publish() {
	m.mu.Lock()
	prompts := make([]Prompt, len(m.pending))
	for i, pending := range m.pending {
		prompts[i] = pending.prompt
	}
	m.mu.Unlock()

	line, err := json.Marshal(map[string]any{"prompts": prompts})
	if err != nil {
		log.Printf("encode state: %v", err)
		return
	}
	m.outMu.Lock()
	defer m.outMu.Unlock()
	if _, err := m.out.Write(append(line, '\n')); err != nil {
		log.Printf("write state: %v", err)
	}
}

func (m *Manager) ask(kind, appID string, offer []Shortcut) ([]Shortcut, error) {
	pending := m.enqueue(kind, appID, offer)
	m.publish()

	shortcuts, answered := <-pending.answer
	if !answered {
		return nil, errDenied
	}
	return shortcuts, nil
}

func (m *Manager) enqueue(kind, appID string, offer []Shortcut) *pendingPrompt {
	m.mu.Lock()
	defer m.mu.Unlock()

	m.pending = slices.DeleteFunc(m.pending, func(stale *pendingPrompt) bool {
		if stale.prompt.AppID != appID {
			return false
		}
		close(stale.answer)
		return true
	})

	m.lastToken++
	pending := &pendingPrompt{
		prompt: Prompt{
			Token:     strconv.FormatUint(m.lastToken, 10),
			Kind:      kind,
			AppID:     appID,
			Shortcuts: offer,
		},
		answer: make(chan []Shortcut, 1),
	}
	m.pending = append(m.pending, pending)
	return pending
}

func (m *Manager) remember(appID string, shortcuts []Shortcut) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if slices.EqualFunc(m.shortcutsLocked(appID), shortcuts, sameShortcut) {
		return
	}
	m.setShortcutsLocked(appID, shortcuts)
	m.persistLocked()
}

func (m *Manager) appIndexLocked(appID string) int {
	return slices.IndexFunc(m.apps, func(app App) bool { return app.ID == appID })
}

func (m *Manager) shortcutsLocked(appID string) []Shortcut {
	index := m.appIndexLocked(appID)
	if index < 0 {
		return nil
	}
	return m.apps[index].Shortcuts
}

func (m *Manager) setShortcutsLocked(appID string, shortcuts []Shortcut) {
	index := m.appIndexLocked(appID)
	if index < 0 {
		m.apps = append(m.apps, App{ID: appID, Shortcuts: shortcuts})
		return
	}
	m.apps[index].Shortcuts = shortcuts
}

func (m *Manager) persistLocked() {
	if err := saveApps(m.path, m.apps); err != nil {
		log.Printf("save shortcuts: %v", err)
	}
}

func (m *Manager) takePendingLocked(token string) *pendingPrompt {
	index := slices.IndexFunc(m.pending, func(pending *pendingPrompt) bool { return pending.prompt.Token == token })
	if index < 0 {
		return nil
	}
	pending := m.pending[index]
	m.pending = slices.Delete(m.pending, index, index+1)
	return pending
}

func mergeRequested(saved, requested []Shortcut) ([]Shortcut, bool) {
	offer := make([]Shortcut, 0, len(requested))
	hasNew := false
	for _, shortcut := range requested {
		shortcut.Preferred = shortcut.Triggers
		index := slices.IndexFunc(saved, func(known Shortcut) bool { return known.ID == shortcut.ID })
		if index < 0 {
			hasNew = true
			offer = append(offer, shortcut)
			continue
		}
		shortcut.Triggers = saved[index].Triggers
		offer = append(offer, shortcut)
	}
	return offer, hasNew
}

func applyEdits(offer []Shortcut, edits []TriggerEdit) []Shortcut {
	shortcuts := make([]Shortcut, len(offer))
	for i, shortcut := range offer {
		index := slices.IndexFunc(edits, func(edit TriggerEdit) bool { return edit.ID == shortcut.ID })
		if index >= 0 {
			shortcut.Triggers = cleanTriggers(edits[index].Triggers)
		}
		shortcuts[i] = shortcut
	}
	return shortcuts
}

func cleanTriggers(triggers []string) []string {
	cleaned := make([]string, 0, len(triggers))
	for _, trigger := range triggers {
		trigger = strings.TrimSpace(trigger)
		if trigger == "" || slices.Contains(cleaned, trigger) {
			continue
		}
		cleaned = append(cleaned, trigger)
	}
	return cleaned
}

func sameShortcut(a, b Shortcut) bool {
	return a.ID == b.ID && a.Description == b.Description && slices.Equal(a.Triggers, b.Triggers) && slices.Equal(a.Preferred, b.Preferred)
}
