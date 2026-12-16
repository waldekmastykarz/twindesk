import AppKit
import SwiftUI

@main
struct DiagramCheck {
    static func main() {
        let valid = """
        ```twin-diagram
        {"title":"Request flow","normal":{"label":"Normal flow","steps":[{"title":"Caller A","detail":"Starts a request."},{"title":"Caller B","detail":"Reuses the promise."}],"result":"One request serves both."},"whatIf":{"label":"If it fails","steps":[{"title":"Request rejects","detail":"Both callers receive the error."},{"title":"Evict","detail":"A later call retries."}],"result":"Failure does not remain cached."}}
        ```
        """
        let blocks = Markdown.parse(valid)
        guard case .diagram(let diagram) = blocks.first else {
            fatalError("A valid twin-diagram block should parse as an interactive diagram.")
        }
        precondition(diagram.normal.steps.count == 2)
        precondition(diagram.whatIf.result == "Failure does not remain cached.")

        let malformed = """
        ```twin-diagram
        {"title":"Incomplete"}
        ```
        """
        guard case .code(let language, _) = Markdown.parse(malformed).first, language == "twin-diagram" else {
            fatalError("Malformed diagrams should remain visible as ordinary code.")
        }

        print("Valid diagram and malformed fallback passed.")
    }
}
