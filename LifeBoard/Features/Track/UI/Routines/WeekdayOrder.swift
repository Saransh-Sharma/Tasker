import LifeBoardDomain

extension Weekday {
    /// The seven stored weekday numbers, 1 (Sunday) through 7, in the order a
    /// week that starts on `first` shows them.
    static func numbers(startingOn first: Weekday) -> [Int] {
        (0..<7).map { (first.number - 1 + $0) % 7 + 1 }
    }
}
