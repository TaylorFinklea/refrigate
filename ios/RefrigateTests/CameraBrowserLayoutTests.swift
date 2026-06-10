import SwiftUI
import Testing
@testable import Refrigate

@Suite struct CameraBrowserLayoutTests {
    @Test func storedValueFallsBackToList() {
        #expect(CameraBrowserLayout.storedValue("not-real") == .list)
    }

    @Test func compactGridUsesCurrentGridColumnCounts() {
        #expect(CameraBrowserLayout.compactGrid.gridColumnCount(horizontalSizeClass: .compact) == 2)
        #expect(CameraBrowserLayout.compactGrid.gridColumnCount(horizontalSizeClass: .regular) == 3)
    }

    @Test func compactGridUsesFourColumnsOnWideRegularScreens() {
        #expect(CameraBrowserLayout.compactGrid.gridColumnCount(horizontalSizeClass: .regular, availableWidth: 820) == 3)
        #expect(CameraBrowserLayout.compactGrid.gridColumnCount(horizontalSizeClass: .regular, availableWidth: 900) == 4)
        #expect(CameraBrowserLayout.compactGrid.gridColumnCount(horizontalSizeClass: .regular, availableWidth: 1024) == 4)
    }

    @Test func largeGridIsAlwaysSingleColumn() {
        #expect(CameraBrowserLayout.largeGrid.gridColumnCount(horizontalSizeClass: .compact) == 1)
        #expect(CameraBrowserLayout.largeGrid.gridColumnCount(horizontalSizeClass: .regular) == 1)
        #expect(CameraBrowserLayout.largeGrid.gridColumnCount(horizontalSizeClass: .regular, availableWidth: 1024) == 1)
    }

    @Test func listIsNotAGridMode() {
        #expect(CameraBrowserLayout.list.isGrid == false)
        #expect(CameraBrowserLayout.compactGrid.isGrid)
        #expect(CameraBrowserLayout.largeGrid.isGrid)
    }
}
