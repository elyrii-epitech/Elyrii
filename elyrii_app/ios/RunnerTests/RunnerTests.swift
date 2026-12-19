import UIKit
import XCTest

final class RunnerTests: XCTestCase {
  func testLaunchArtworkMatchesFlutterSize() throws {
    let image = try XCTUnwrap(UIImage(named: "LaunchImage"))
    XCTAssertEqual(image.size, CGSize(width: 288, height: 288))
    XCTAssertNotNil(UIImage(named: "LaunchBackground"))
  }
}
