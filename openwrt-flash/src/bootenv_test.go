package main

import (
	"bytes"
	"testing"
)

func sampleStockEntries() []envKV {
	return []envKV{
		{key: "baudrate", value: "115200"},
		{key: "bootargs", value: bootargsFactory},
		{key: "bootcmd", value: bootcmdFactory},
		{key: "bootdelay", value: "2"},
		{key: "ethaddr", value: "02:00:00:00:00:01"},
		{key: "netmask", value: "255.255.255.0"},
	}
}

func TestEnvRoundTrip(t *testing.T) {
	entries := sampleStockEntries()
	raw, err := encodeUBootEnv(entries)
	if err != nil {
		t.Fatalf("encodeUBootEnv: %v", err)
	}
	if len(raw) != p17Size {
		t.Fatalf("len=%d want %d", len(raw), p17Size)
	}
	got, err := parseUBootEnv(raw)
	if err != nil {
		t.Fatalf("parseUBootEnv: %v", err)
	}
	if len(got) != len(entries) {
		t.Fatalf("entries=%d want %d", len(got), len(entries))
	}
	for i := range entries {
		if got[i] != entries[i] {
			t.Fatalf("entry %d: got %+v want %+v", i, got[i], entries[i])
		}
	}
	if bootEnvState(got) != "factory" {
		t.Fatalf("state=%q want factory", bootEnvState(got))
	}
}

func TestEnvRejectsBadCRCAndSize(t *testing.T) {
	raw, err := encodeUBootEnv(sampleStockEntries())
	if err != nil {
		t.Fatal(err)
	}
	bad := append([]byte(nil), raw...)
	bad[100] ^= 0xff
	if _, err := parseUBootEnv(bad); err == nil {
		t.Fatal("corrupted CRC was accepted")
	}
	if _, err := parseUBootEnv(raw[:p17Size-1]); err == nil {
		t.Fatal("short buffer was accepted")
	}
}

func TestOpenWrtAndFactoryTransitions(t *testing.T) {
	stockEntries := sampleStockEntries()
	stockRaw, err := encodeUBootEnv(stockEntries)
	if err != nil {
		t.Fatal(err)
	}

	openEntries, err := applyBootEnvMode(stockEntries, "openwrt")
	if err != nil {
		t.Fatalf("apply openwrt: %v", err)
	}
	if bootEnvState(openEntries) != "openwrt" {
		t.Fatalf("state=%q want openwrt", bootEnvState(openEntries))
	}
	if v, _ := envGet(openEntries, "baudrate"); v != "115200" {
		t.Fatalf("unrelated variable lost: baudrate=%q", v)
	}
	if v, _ := envGet(openEntries, "ethaddr"); v != "02:00:00:00:00:01" {
		t.Fatalf("unrelated variable lost: ethaddr=%q", v)
	}
	openRaw, err := encodeUBootEnv(openEntries)
	if err != nil {
		t.Fatal(err)
	}
	if bytes.Equal(openRaw, stockRaw) {
		t.Fatal("openwrt env identical to stock env")
	}

	factoryEntries, err := applyBootEnvMode(openEntries, "factory")
	if err != nil {
		t.Fatalf("apply factory: %v", err)
	}
	if bootEnvState(factoryEntries) != "factory" {
		t.Fatalf("state=%q want factory", bootEnvState(factoryEntries))
	}
	if _, ok := envGet(factoryEntries, "do_boot"); ok {
		t.Fatal("do_boot still present after factory transition")
	}
	factoryRaw, err := encodeUBootEnv(factoryEntries)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(factoryRaw, stockRaw) {
		t.Fatal("round-trip openwrt -> factory changed the original env block")
	}
}
