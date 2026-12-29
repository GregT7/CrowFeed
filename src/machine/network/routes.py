"""Flask routes for hotspot and SSH status. Responses never include secrets."""

from __future__ import annotations

from flask import Flask, jsonify, request

from network import hotspot, ssh_access


def register_network_routes(app: Flask, mock: bool | None = None) -> None:
    @app.route("/network/hotspot", methods=["GET"])
    def hotspot_status():
        return jsonify(hotspot.public_status(mock=mock))

    @app.route("/network/hotspot", methods=["POST"])
    def hotspot_apply():
        data = request.get_json(silent=True) or {}
        password = data.get("password", "")
        try:
            status = hotspot.apply_hotspot(data.get("ssid", ""), password, mock=mock)
        except ValueError as exc:
            return jsonify({"ok": False, "error": str(exc)}), 400
        except Exception as exc:
            return jsonify({"ok": False, "error": hotspot.safe_error(exc, (password,))}), 500
        return jsonify(status)

    @app.route("/network/ssh", methods=["GET"])
    def ssh_status():
        return jsonify(ssh_access.public_status(mock=mock))

    @app.route("/network/ssh", methods=["POST"])
    def ssh_apply():
        data = request.get_json(silent=True) or {}
        if data.get("private_key") or data.get("ssh_private_key"):
            return jsonify({"ok": False, "error": "Keep the SSH private key on the phone"}), 400
        try:
            status = ssh_access.apply_operator_only(mock=mock)
        except Exception as exc:
            return jsonify({"ok": False, "error": hotspot.safe_error(exc)}), 500
        return jsonify(status)

    @app.route("/network/ssh/authorized_key", methods=["POST"])
    def ssh_authorized_key():
        data = request.get_json(silent=True) or {}
        public_key = data.get("public_key", "")
        if ssh_access.looks_like_private_key(str(public_key)):
            return jsonify({"ok": False, "error": "Send the SSH public key, not the private key"}), 400
        try:
            status = ssh_access.add_authorized_key(public_key, mock=mock)
        except ValueError as exc:
            return jsonify({"ok": False, "error": str(exc)}), 400
        except Exception as exc:
            return jsonify({"ok": False, "error": hotspot.safe_error(exc)}), 500
        return jsonify(status)
