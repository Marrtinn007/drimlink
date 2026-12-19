# DrimLink — Offline Encrypted BLE Mesh Chat

**DrimLink** is an offline peer-to-peer End-to-End Encrypted (E2EE) chat app built for concerts, music festivals, and zero-connectivity environments.

## Phase 1 MVP Features
- **Zero-Internet BLE Dual-Role (`packages/drimlink_ble`)**: 100% custom native Swift `CoreBluetooth` (`CBCentralManager` + `CBPeripheralManager` GATT Server) — free for future commercial monetization with no third-party paid BLE license restrictions.
- **End-to-End Encryption (`lib/identity_crypto`)**:
  - **X25519** Elliptic-Curve Diffie-Hellman key agreement
  - **HKDF-SHA256** directional session key derivation
  - **ChaCha20-Poly1305** AEAD encryption with 26-byte header **AAD** binding
  - Self-certifying 8-byte User IDs (`SHA-256(publicKey)[0..8]`)
  - iOS Keychain storage (`flutter_secure_storage`) with automatic protected sandbox fallback for free-Apple-ID Sideloadly installs (`-34018`)
- **Compact Binary Protocol & MTU Framing (`lib/ble_transport`, `lib/mesh_router`)**:
  - 55-byte binary packet header + variable ciphertext + authenticated E2EE delivery receipts (`✓✓ E2EE`)
  - Dynamic 6-byte chunk framing across BLE MTUs from 20 to 512 bytes
  - Bounded LRU `SeenMessageCache` ready for Phase 2 multi-hop TTL relay
- **Offline QR Pairing & SQLite Storage (`lib/ui_storage`)**:
  - Fast offline QR pass display & camera scanner (`qr_flutter`, `mobile_scanner`)
  - Local SQLite persistence (`sqflite`)

---

## Build Unsigned `.ipa` on Windows (GitHub Actions + Sideloadly)

1. Push this repository to **GitHub** (`main` branch).
2. Open the **Actions** tab on GitHub -> select **Build DrimLink Unsigned iOS IPA**.
3. Once green, download the **`DrimLink-unsigned-ipa`** artifact and unzip it to get **`DrimLink-unsigned.ipa`**.
4. Open **Sideloadly** on Windows:
   - Connect your **iPhone** (and then your **iPad**) via USB.
   - Drag `DrimLink-unsigned.ipa` into Sideloadly, enter your Apple ID, and click **Start**.
   - On iPhone & iPad: go to **Settings → General → VPN & Device Management** and trust your developer profile (and enable **Developer Mode** under Privacy & Security if on iOS 16+).
5. Launch **DrimLink** on both devices, allow Bluetooth & Camera permissions, scan each other's **QR Pass** (pair both ways so each device has the other's public key), turn on **Airplane Mode + Bluetooth ON**, and start chatting!
