import copy
import fcntl
import importlib.util
import ipaddress
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("heal", Path(__file__).with_name("syncthing-heal.py"))
heal = importlib.util.module_from_spec(spec)
spec.loader.exec_module(heal)

WIFI = "tcp://172.16.8.138:22000"
WIRED = "tcp://192.168.100.2:22000"
THUNDERBOLT = "tcp://10.0.1.2:22000"
LINKS = [
    {"device": "bridge0", "rank": 0, "networks": [ipaddress.ip_network("10.0.1.0/24")]},
    {"device": "en0", "rank": 1, "networks": [ipaddress.ip_network("192.168.100.0/24")]},
    {"device": "en1", "rank": 2, "networks": [ipaddress.ip_network("172.16.8.0/22")]},
]


class FakeAPI:
    def __init__(self):
        self.devices = {"peer": {"deviceID": "peer", "name": "peer", "addresses": ["dynamic", WIFI], "allowedNetworks": [], "paused": False}}
        self.available = {"peer": {WIFI, WIRED, THUNDERBOLT}}
        self.discovered = {"peer": {"addresses": [WIRED]}}
        self.calls = []
        self.addresses = {"peer": WIFI}
        self.fail = None

    def connections(self):
        return {dev_id: {"connected": bool(address), "address": address.removeprefix("tcp://") if address else ""}
                for dev_id, address in self.addresses.items()}

    def request(self, key, path, method="GET", body=None):
        if self.fail and self.fail(path, method, body):
            raise OSError("API unavailable")
        if path == "/rest/system/status":
            return {"myID": "self"}
        if path == "/rest/system/discovery":
            return copy.deepcopy(self.discovered)
        if path == "/rest/system/connections":
            return {"connections": self.connections()}
        if path == "/rest/config/devices":
            return copy.deepcopy(list(self.devices.values()))
        dev_id = path.rsplit("/", 1)[1]
        if method == "PATCH":
            self.calls.append((dev_id, copy.deepcopy(body)))
            self.devices[dev_id].update(copy.deepcopy(body))
            device = self.devices[dev_id]
            if device["paused"]:
                self.addresses[dev_id] = None
            elif not self.addresses.get(dev_id):
                allowed = device.get("allowedNetworks", [])
                self.addresses[dev_id] = next((address for address in device["addresses"]
                    if address in self.available.get(dev_id, set())
                    and (not allowed or heal.address_host(address) + "/32" in allowed)), None)
            return None
        return copy.deepcopy(self.devices[dev_id])


class HealTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.api = FakeAPI()
        self.clock = 0.0
        self.state = {}
        self.patches = [
            patch.object(heal, "STATE_DIR", self.directory.name),
            patch.object(heal, "STATE_FILE", str(Path(self.directory.name) / "state.json")),
            patch.object(heal, "START", 0.0),
            patch.object(heal, "api_request", self.api.request),
            patch.object(heal, "active_links", return_value=copy.deepcopy(LINKS)),
            patch.object(heal, "route_matches", return_value=True),
            patch.object(heal, "is_port_open", return_value=True),
            patch.object(heal.time, "monotonic", side_effect=lambda: self.clock),
            patch.object(heal.time, "sleep", side_effect=self.advance),
        ]
        for item in self.patches:
            item.start()
            self.addCleanup(item.stop)

    def advance(self, seconds):
        self.clock += seconds

    def prefer(self):
        heal.prefer_links("key", "self", copy.deepcopy(list(self.api.devices.values())), self.api.connections(), self.state)

    def switch(self, address=WIRED):
        return heal.switch_preferred("key", copy.deepcopy(self.api.devices["peer"]), address, self.state)

    def test_wired_return_then_wifi_fallback_then_wired_return(self):
        self.prefer()
        self.assertEqual(self.api.addresses["peer"], WIRED)
        self.api.available["peer"] = {WIFI}
        with patch.object(heal, "active_links", return_value=[LINKS[2]]):
            self.prefer()
        self.assertEqual(self.api.addresses["peer"], WIFI)
        self.assertEqual(self.api.devices["peer"]["allowedNetworks"], [])
        self.assertEqual(self.state, {})
        self.api.available["peer"].add(WIRED)
        self.api.discovered = {}
        self.prefer()
        self.assertEqual(self.api.addresses["peer"], WIRED)

    def test_thunderbolt_precedes_ethernet(self):
        self.api.discovered["peer"]["addresses"] = [WIRED, THUNDERBOLT]
        self.prefer()
        self.assertEqual(self.api.addresses["peer"], THUNDERBOLT)

    def test_upgrade_managed_ethernet_to_thunderbolt(self):
        self.prefer()
        self.api.discovered["peer"]["addresses"].append(THUNDERBOLT)
        self.prefer()
        self.assertEqual(self.api.addresses["peer"], THUNDERBOLT)
        self.assertIn(WIFI, self.state["peer"]["original"]["addresses"])

    def test_stable_wired_connection_is_not_restarted(self):
        self.prefer()
        self.api.calls.clear()
        self.prefer()
        self.assertEqual(self.api.calls, [])

    def test_user_paused_device_stays_paused(self):
        self.prefer()
        self.api.devices["peer"]["paused"] = True
        self.api.calls.clear()
        self.prefer()
        self.assertEqual(self.api.calls, [])

    def test_manual_network_policy_is_not_overridden(self):
        self.api.devices["peer"]["allowedNetworks"] = ["172.16.8.0/22"]
        self.prefer()
        self.assertEqual(self.api.calls, [])

    def test_manual_edits_release_our_restriction_only(self):
        self.prefer()
        self.api.devices["peer"]["addresses"] = [THUNDERBOLT]
        self.prefer()
        self.assertEqual(self.api.devices["peer"]["addresses"], [THUNDERBOLT])
        self.assertEqual(self.api.devices["peer"]["allowedNetworks"], [])
        self.assertEqual(self.state, {})

    def test_wrong_device_at_candidate_restores_wifi(self):
        self.api.available["peer"] = {WIFI}
        self.assertFalse(self.switch())
        self.assertEqual(self.api.addresses["peer"], WIFI)
        self.assertEqual(self.api.devices["peer"]["allowedNetworks"], [])
        self.assertEqual(self.state, {})

    def test_failed_patch_resumes_original_connection(self):
        self.api.fail = lambda path, method, body: method == "PATCH" and body.get("addresses") == [WIRED]
        with self.assertRaises(OSError):
            self.switch()
        self.assertEqual(self.api.addresses["peer"], WIFI)
        self.assertFalse(self.api.devices["peer"]["paused"])
        self.assertEqual(self.state, {})

    def test_interrupted_switch_recovers_on_next_run(self):
        self.prefer()
        self.state["peer"].update(phase="switching", resume=True)
        self.api.devices["peer"]["paused"] = True
        self.api.addresses["peer"] = None
        self.prefer()
        self.assertEqual(self.api.addresses["peer"], WIFI)
        self.assertFalse(self.api.devices["peer"]["paused"])
        self.assertEqual(self.state, {})

    def test_interrupted_upgrade_restores_original_network_policy(self):
        self.prefer()
        self.state["peer"]["before"] = copy.deepcopy(self.state["peer"]["managed"])
        self.state["peer"]["managed"] = {"addresses": [THUNDERBOLT], "allowedNetworks": ["10.0.1.2/32"]}
        self.state["peer"].update(phase="switching", resume=True)
        self.api.devices["peer"]["paused"] = True
        self.api.addresses["peer"] = None
        self.prefer()
        self.assertEqual(self.api.addresses["peer"], WIFI)
        self.assertEqual(self.api.devices["peer"]["allowedNetworks"], [])

    def test_timeout_restores_wifi(self):
        self.api.available["peer"] = {WIFI}
        with patch.object(heal.time, "sleep", side_effect=TimeoutError("deadline")):
            with self.assertRaises(TimeoutError):
                self.switch()
        self.assertEqual(self.api.addresses["peer"], WIFI)
        self.assertEqual(self.state, {})

    def test_no_route_does_not_interrupt_wifi(self):
        with patch.object(heal, "route_matches", return_value=False):
            self.prefer()
        self.assertEqual(self.api.calls, [])

    def test_ipv6_scoped_thunderbolt_is_already_preferred(self):
        conn = {"connected": True, "address": "[fe80::1%bridge0]:22000"}
        result = heal.preferred_address(self.api.devices["peer"], conn, {"addresses": [THUNDERBOLT]}, LINKS)
        self.assertIsNone(result)

    def test_mixed_wifi_data_connection_is_upgraded(self):
        self.api.devices["peer"]["addresses"].append(WIRED)
        conn = {"connected": True, "primary": {"address": "192.168.100.2:22000"},
                "secondary": [{"address": "172.16.8.138:22000"}]}
        self.assertEqual(heal.preferred_address(self.api.devices["peer"], conn, {}, LINKS), WIRED)

    def test_two_dhcp_changes_are_recovered_by_device_identity(self):
        self.api.devices["second"] = dict(self.api.devices["peer"], deviceID="second", name="second")
        self.api.addresses = {"peer": None, "second": None}
        self.api.available = {"peer": {"tcp://172.16.8.140:22000"}, "second": {"tcp://172.16.8.141:22000"}}
        self.api.devices["peer"]["addresses"].append(WIRED)
        with patch.object(heal, "scan_open_hosts", return_value=["172.16.8.140", "172.16.8.141"]):
            heal.heal("key", "self", copy.deepcopy(list(self.api.devices.values())), self.api.connections(), self.state)
        self.assertEqual(self.api.addresses["peer"], "tcp://172.16.8.140:22000")
        self.assertEqual(self.api.addresses["second"], "tcp://172.16.8.141:22000")
        self.assertIn(WIRED, self.api.devices["peer"]["addresses"])
        self.assertEqual(self.state, {})

    def test_state_is_persistent_and_local(self):
        self.prefer()
        self.assertEqual(heal.load_state(), self.state)
        self.assertEqual(Path(heal.STATE_FILE).stat().st_mode & 0o777, 0o600)

    def test_parallel_run_does_not_change_connections(self):
        with open(Path(self.directory.name) / "syncthing-heal.lock", "a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with patch.object(heal, "read_api_key", return_value="key"):
                self.assertEqual(heal.main(), 0)
        self.assertEqual(self.api.calls, [])

    def test_main_restores_probe_on_interruption(self):
        self.api.addresses["peer"] = None
        self.api.available["peer"] = set()
        self.api.discovered = {}
        with patch.object(heal, "read_api_key", return_value="key"), \
                patch.object(heal, "scan_open_hosts", return_value=["172.16.8.140"]), \
                patch.object(heal.time, "sleep", side_effect=TimeoutError("deadline")):
            heal.main()
        self.assertEqual(self.api.devices["peer"]["addresses"], ["dynamic", WIFI])
        self.assertEqual(heal.load_state(), {})

    def test_failed_restore_remains_recoverable(self):
        self.prefer()
        self.state["peer"]["phase"] = "switching"
        heal.save_state(self.state)
        self.api.fail = lambda path, method, body: method == "PATCH"
        with self.assertRaises(OSError):
            heal.restore_device("key", "peer", self.state)
        self.assertIn("peer", heal.load_state())
        self.api.fail = None
        self.prefer()
        self.assertEqual(self.api.devices["peer"]["allowedNetworks"], [])

    def test_tcp_failure_does_not_interrupt_wifi(self):
        with patch.object(heal, "is_port_open", return_value=False):
            self.prefer()
        self.assertEqual(self.api.calls, [])

    def test_inactive_hardware_and_vpn_are_not_preferred(self):
        ports = b"Hardware Port: Thunderbolt Bridge\nDevice: bridge0\n\nHardware Port: Ethernet\nDevice: en0\n\nHardware Port: Wi-Fi\nDevice: en1\n"
        interfaces = b"bridge0: flags\n\tinet 10.0.1.1 netmask 0xffffff00\n\tstatus: inactive\nen0: flags\n\tinet 192.168.100.1 netmask 0xffffff00\n\tstatus: active\nen1: flags\n\tinet 172.16.8.137 netmask 0xfffffc00\n\tstatus: active\nutun0: flags\n\tinet 10.0.0.1 netmask 0xffffff00\n\tstatus: active\n"
        original = self.patches[4]
        original.stop()
        with patch.object(heal.subprocess, "check_output", side_effect=[ports, interfaces]):
            links = heal.active_links()
        self.assertEqual([(link["device"], link["rank"]) for link in links], [("en0", 1), ("en1", 2)])


if __name__ == "__main__":
    unittest.main()
