import SwiftUI

/// Illustration colors only. The shore is supplied by the reading surface
/// so the landscape can run into a sheet or canvas without a visible seam.
public struct ScenicPalette: Sendable {
    public let zenith: Color
    public let horizon: Color
    public let glow: Color
    public let light: Color
    public let ridge: Color
    public let slope: Color
    public let shore: Color
    public let water: Color

    private init(_ zenith: String, _ horizon: String, _ glow: String, _ light: String,
                 _ ridge: String, _ slope: String, _ shore: String, _ water: String) {
        self.zenith = Color(UIColor(lifeboardHex: zenith))
        self.horizon = Color(UIColor(lifeboardHex: horizon))
        self.glow = Color(UIColor(lifeboardHex: glow))
        self.light = Color(UIColor(lifeboardHex: light))
        self.ridge = Color(UIColor(lifeboardHex: ridge))
        self.slope = Color(UIColor(lifeboardHex: slope))
        self.shore = Color(UIColor(lifeboardHex: shore))
        self.water = Color(UIColor(lifeboardHex: water))
    }

    public static let dawn = Self("#EBC7C2", "#FFBAA2", "#FFE0B0", "#FFF4D7",
                                  "#BC8492", "#895C78", "#624963", "#907082")
    public static let morning = Self("#C3DFE7", "#FFE8BC", "#FFF4C9", "#FFF7D9",
                                     "#B8B9A5", "#798F82", "#536E69", "#60939C")
    public static let midday = Self("#A9D4E9", "#C7E3EE", "#E5F3F7", "#FFFFF1",
                                    "#94B4BE", "#7294A1", "#416670", "#438294")
    public static let goldenHour = Self("#F9D5A1", "#FFB781", "#FFDD9D", "#FFF8DA",
                                        "#C58878", "#98656B", "#594657", "#916477")
    public static let twilight = Self("#333860", "#886591", "#F1A98B", "#FFF6EA",
                                      "#8F6785", "#674F74", "#403659", "#665880")
    public static let evening = Self("#333456", "#9C7586", "#F3B985", "#FFF3CC",
                                     "#725874", "#554563", "#3F354E", "#BC8890")
    public static let night = Self("#101932", "#39466F", "#B27879", "#FFF7DE",
                                   "#4F5378", "#353B5C", "#232947", "#595679")
}
