
// SDL owns activation and presentation timing. No Cocoa selectors or
// embedded Metal surface refresh hints are available on this platform.
func responds(object: Long, selector: String): Bool = false
impl App {
    func &.refreshInterval(): Double = 0.0
}
