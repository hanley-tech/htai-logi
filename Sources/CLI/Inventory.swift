import Foundation
import IOKit.hid

enum Inventory {
    // Use fixed strings only. Product names from the OS may include personal names.
    static func row(productID: UInt16, transport: String?) -> String {
        let connection: String
        switch transport {
        case "USB": connection = "USB"
        case "Bluetooth": connection = "Bluetooth"
        case "Bluetooth Low Energy", "BluetoothLowEnergy", "BLE": connection = "Bluetooth LE"
        default: connection = "Other or unknown transport"
        }

        let model: String
        switch (connection, productID) {
        case ("USB", 0xc099): model = "G502 X (wired)"
        case ("USB", 0x0afc): model = "Yeti GX"
        default: model = "Logitech HID device"
        }
        return String(format: "046d:%04x", productID) + " · " + connection + " · " + model
    }

    static func report() throws -> String {
        let manager = IOHIDManagerCreate(nil, 0)
        IOHIDManagerSetDeviceMatching(manager, ["VendorID": 0x046d] as CFDictionary)
        guard let set = IOHIDManagerCopyDevices(manager), CFSetGetCount(set) > 0 else {
            return
                "No Logitech HID interfaces found. You can still report your model and connection manually."
        }
        guard let devices = set as? Set<IOHIDDevice> else {
            throw Failure("Could not read the macOS HID device list.")
        }

        // Collapse identical entries. One device can expose multiple HID interfaces.
        var rows = Set<String>()
        for device in devices {
            guard let id = IOHIDDeviceGetProperty(device, "ProductID" as CFString) as? Int,
                let productID = UInt16(exactly: id)
            else {
                throw Failure("A Logitech HID interface did not report a valid product ID.")
            }
            let transport = IOHIDDeviceGetProperty(device, "Transport" as CFString) as? String
            rows.insert(row(productID: productID, transport: transport))
        }
        return
            (rows.sorted() + [
                "",
                "A receiver may expose only its own ID. Include your exact device model and connection in the issue.",
            ]).joined(separator: "\n")
    }
}
