package main

import (
	"fmt"
	"log"
	"slices"

	"github.com/godbus/dbus/v5"
	"github.com/godbus/dbus/v5/introspect"
)

const (
	providerName    = "org.gnome.Settings.GlobalShortcutsProvider"
	providerPath    = dbus.ObjectPath("/org/gnome/Settings/GlobalShortcutsProvider")
	gnomeShellName  = "org.gnome.Shell"
	gnomeShellPath  = dbus.ObjectPath("/org/gnome/Shell")
	gnomeGrabMethod = "GrabAccelerators"

	dbusAccessDenied = "org.freedesktop.DBus.Error.AccessDenied"
	dbusInvalidArgs  = "org.freedesktop.DBus.Error.InvalidArgs"
)

type gnomeShortcut struct {
	ID      string
	Options map[string]dbus.Variant
}

// Stands in for the gnome-control-center service xdg-desktop-portal-gnome asks for triggers.
type providerHandler struct {
	manager *Manager
}

func startProvider(conn *dbus.Conn, manager *Manager) error {
	if !compositorGrabsAccelerators(conn) {
		return fmt.Errorf("%s has no %s; niri 26.04 and older cannot grab portal shortcuts", gnomeShellName, gnomeGrabMethod)
	}

	if err := conn.Export(&providerHandler{manager: manager}, providerPath, providerName); err != nil {
		return fmt.Errorf("export %s: %w", providerName, err)
	}
	node := &introspect.Node{
		Name:       string(providerPath),
		Interfaces: []introspect.Interface{introspect.IntrospectData, providerIntrospection()},
	}
	if err := conn.Export(introspect.NewIntrospectable(node), providerPath, "org.freedesktop.DBus.Introspectable"); err != nil {
		log.Printf("export introspection: %v", err)
	}

	// Queued, not refused: gnome-control-center's provider is bus activated and exits when idle.
	reply, err := conn.RequestName(providerName, 0)
	if err != nil {
		return fmt.Errorf("request %s: %w", providerName, err)
	}
	if reply == dbus.RequestNameReplyInQueue {
		log.Printf("%s is owned by another process, taking over when it exits", providerName)
	}
	return nil
}

func compositorGrabsAccelerators(conn *dbus.Conn) bool {
	node, err := introspect.Call(conn.Object(gnomeShellName, gnomeShellPath))
	if err != nil {
		return false
	}
	for _, iface := range node.Interfaces {
		if iface.Name != gnomeShellName {
			continue
		}
		return slices.ContainsFunc(iface.Methods, func(method introspect.Method) bool { return method.Name == gnomeGrabMethod })
	}
	return false
}

func (h *providerHandler) BindShortcuts(appID, _ string, requested []gnomeShortcut) ([]gnomeShortcut, *dbus.Error) {
	if appID == "" {
		return nil, dbus.NewError(dbusInvalidArgs, []any{"app id required"})
	}
	shortcuts, err := h.manager.Bind(appID, requestedShortcuts(requested))
	if err != nil {
		return nil, dbus.NewError(dbusAccessDenied, []any{err.Error()})
	}
	return gnomeShortcuts(shortcuts), nil
}

func (h *providerHandler) ConfigureShortcuts(appID, _ string) ([]gnomeShortcut, *dbus.Error) {
	if appID == "" {
		return nil, dbus.NewError(dbusInvalidArgs, []any{"app id required"})
	}
	shortcuts, err := h.manager.Configure(appID)
	if err != nil {
		return nil, dbus.NewError(dbusAccessDenied, []any{err.Error()})
	}
	return gnomeShortcuts(shortcuts), nil
}

func requestedShortcuts(requested []gnomeShortcut) []Shortcut {
	shortcuts := make([]Shortcut, 0, len(requested))
	for _, request := range requested {
		if request.ID == "" {
			continue
		}
		description, _ := variantValue[string](request.Options, "description")
		shortcuts = append(shortcuts, Shortcut{
			ID:          request.ID,
			Description: description,
			Triggers:    preferredTriggers(request.Options),
		})
	}
	return shortcuts
}

func preferredTriggers(options map[string]dbus.Variant) []string {
	accelerators, isList := variantValue[[]string](options, "preferred_trigger")
	if !isList {
		single, _ := variantValue[string](options, "preferred_trigger")
		accelerators = []string{single}
	}

	triggers := make([]string, 0, len(accelerators))
	for _, accelerator := range accelerators {
		trigger := triggerFromAccelerator(accelerator)
		if trigger == "" {
			continue
		}
		triggers = append(triggers, trigger)
	}
	return triggers
}

func variantValue[T any](options map[string]dbus.Variant, key string) (T, bool) {
	variant, ok := options[key]
	if !ok {
		var zero T
		return zero, false
	}
	value, ok := variant.Value().(T)
	return value, ok
}

func gnomeShortcuts(shortcuts []Shortcut) []gnomeShortcut {
	result := make([]gnomeShortcut, 0, len(shortcuts))
	for _, shortcut := range shortcuts {
		options := map[string]dbus.Variant{
			"shortcuts": dbus.MakeVariant(gnomeAccelerators(shortcut)),
		}
		if shortcut.Description != "" {
			options["description"] = dbus.MakeVariant(shortcut.Description)
		}
		result = append(result, gnomeShortcut{ID: shortcut.ID, Options: options})
	}
	return result
}

func gnomeAccelerators(shortcut Shortcut) []string {
	accelerators := make([]string, 0, len(shortcut.Triggers))
	for _, trigger := range shortcut.Triggers {
		accelerator, expressible := gnomeAccelerator(trigger)
		if !expressible {
			log.Printf("shortcut %s: trigger %q has no GNOME accelerator form", shortcut.ID, trigger)
			continue
		}
		accelerators = append(accelerators, accelerator)
	}
	return accelerators
}

func providerIntrospection() introspect.Interface {
	return introspect.Interface{
		Name: providerName,
		Methods: []introspect.Method{
			{
				Name: "BindShortcuts",
				Args: []introspect.Arg{
					{Name: "app_id", Type: "s", Direction: "in"},
					{Name: "parent_window", Type: "s", Direction: "in"},
					{Name: "shortcuts", Type: "a(sa{sv})", Direction: "in"},
					{Name: "results", Type: "a(sa{sv})", Direction: "out"},
				},
			},
			{
				Name: "ConfigureShortcuts",
				Args: []introspect.Arg{
					{Name: "app_id", Type: "s", Direction: "in"},
					{Name: "parent_window", Type: "s", Direction: "in"},
					{Name: "results", Type: "a(sa{sv})", Direction: "out"},
				},
			},
		},
	}
}
