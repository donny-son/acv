// One byte per event on the sender's private helper pipe. These are status
// reports only. Permission grants and pairing decisions stay in their owners.
public enum AccessEvent: UInt8 {
    case connected = 1, disconnected, needsControl, controlReady, networkDenied
}
