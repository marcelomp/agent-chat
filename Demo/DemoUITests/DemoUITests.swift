//
//  DemoUITests.swift
//  DemoUITests
//
//  Created by Marcelo Mendes Pereira on 12/28/26.
//

import Testing
import XCUIAutomation

@MainActor
struct DemoUITests {
    let app = XCUIApplication()

    init() {
        // UI tests must launch the application that they test.
        app.launch()
    }

    @Test func example() {
        // Use APIs like `#expect(...)` to check expected conditions.

        // XCUIAutomation Documentation
        // https://developer.apple.com/documentation/xcuiautomation

        // Swift Testing Documentation
        // https://developer.apple.com/documentation/testing
    }

}
