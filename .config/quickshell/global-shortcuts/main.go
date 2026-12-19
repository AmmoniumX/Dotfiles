// qs-global-shortcuts answers xdg-desktop-portal-gnome's shortcut prompts through a Quickshell dialog.
//
// stdout: one JSON line per change, {"prompts":[{token,kind,appId,shortcuts}]}.
// stdin:  {"op":"submit","token":"1","shortcuts":[{"id":"x","triggers":["Super+a"]}]} or {"op":"cancel","token":"1"}.
// The daemon exits when stdin closes, so it lives exactly as long as the shell that spawned it.
//
// Adapted from DMS (https://github.com/duxlabs-dev/dux-shell, core/internal/server/globalshortcuts),
// MIT licensed, see LICENSE in this directory.
package main

import (
	"bufio"
	"encoding/json"
	"log"
	"os"

	"github.com/godbus/dbus/v5"
)

type command struct {
	Op        string        `json:"op"`
	Token     string        `json:"token"`
	Shortcuts []TriggerEdit `json:"shortcuts"`
}

func main() {
	log.SetFlags(0)
	log.SetPrefix("qs-global-shortcuts: ")

	path, err := storePath()
	if err != nil {
		log.Fatal(err)
	}
	manager := newManager(path, os.Stdout)

	conn, err := dbus.ConnectSessionBus()
	if err != nil {
		log.Fatalf("connect to session bus: %v", err)
	}
	defer conn.Close()

	if err := startProvider(conn, manager); err != nil {
		log.Fatal(err)
	}
	manager.publish()

	scanner := bufio.NewScanner(os.Stdin)
	for scanner.Scan() {
		var cmd command
		if err := json.Unmarshal(scanner.Bytes(), &cmd); err != nil {
			log.Printf("bad command: %v", err)
			continue
		}
		switch cmd.Op {
		case "submit":
			err = manager.Submit(cmd.Token, cmd.Shortcuts)
		case "cancel":
			err = manager.Cancel(cmd.Token)
		default:
			log.Printf("unknown op %q", cmd.Op)
			continue
		}
		if err != nil {
			log.Printf("%s %s: %v", cmd.Op, cmd.Token, err)
		}
	}
}
