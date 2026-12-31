bridge .C {
    func @foreignName("azs_choose")(title: String): String
    func @foreignName("azs_ensure")(location: String): Int
    func @foreignName("azs_name")(initial: String): String
}
func chooseStartupPath(title: String, location: String, appPackage: Bool = false, project: Bool = false): String = azsChoose(title)
func ensureStartupDirectory(location: String): Bool = azsEnsure(location) != 0
func startupName(path: String): String {
    var name = ""
    for part in split(path, "/") then name = part
    return name
}
func studioBundleResources(): String = azsEnvironment("AZORA_STUDIO_RESOURCES")
func startupBundleValue(key: String): String = ""
func useBundledStudioToolchain() {}
func windowsProjectName(initial: String): String = azsName(initial)
