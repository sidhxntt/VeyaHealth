import Testing
@testable import VeyaHealth

/// My Fitness's food list (`Resources/Foods.json`): it loads from the app bundle, and search finds everyday foods.
struct FoodDatabaseTests {
    @Test func loadsTheBundledList() {
        #expect(FoodDatabase.all.count > 1000)
    }

    @Test func emptyQueryFindsNothing() {
        #expect(FoodDatabase.search("").isEmpty)
        #expect(FoodDatabase.search("  ,  ").isEmpty)
    }

    @Test func findsEverydayFoods() {
        for query in ["rice", "egg", "dal", "banana"] {
            #expect(!FoodDatabase.search(query).isEmpty, "nothing found for \(query)")
        }
    }

    @Test func respectsTheLimit() {
        #expect(FoodDatabase.search("a", limit: 3).count <= 3)
    }

    @Test func itemRoundTrips() throws {
        let first = try #require(FoodDatabase.search("rice").first)
        #expect(FoodDatabase.item(first.id) == first)
    }
}
