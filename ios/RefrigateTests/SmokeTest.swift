import Testing

@Suite struct SmokeTest {
    @Test func arithmeticStillWorks() {
        #expect(1 + 1 == 2)
    }
}
