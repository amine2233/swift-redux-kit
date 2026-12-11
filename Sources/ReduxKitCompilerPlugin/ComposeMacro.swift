import SwiftCompilerPlugin
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

@main
struct ReduxKitPlugin: CompilerPlugin {
    let providingMacros: [Macro.Type] = [ComposeMacro.self]
}

struct ComposeMacro: MemberMacro {
    static func expansion(
        of node: AttributeSyntax,
        providingMembersOf declaration: some DeclGroupSyntax,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard case let .argumentList(features) = node.arguments, !features.isEmpty else {
            throw MacroExpansionErrorMessage("@compose requires at least one feature")
        }

        let reducers = try features.map { feature -> String in
            guard let call = feature.expression.as(FunctionCallExprSyntax.self),
                  call.calledExpression.trimmedDescription == ".init"
                    || call.calledExpression.trimmedDescription == "ReducerComposition",
                  call.arguments.count == 3,
                  let state = call.arguments.first(where: { $0.label?.text == "state" }),
                  let reducer = call.arguments.first(where: { $0.label?.text == "reducer" }),
                  let action = call.arguments.first(where: { $0.label?.text == "actionCase" })
            else {
                throw MacroExpansionErrorMessage(
                    "Use .init(state:actionCase:reducer:) for each @compose feature"
                )
            }

            let stateMember = try identifier(in: state.expression, label: "state")
            let actionCase = try identifier(in: action.expression, label: "actionCase")
            return """
            (\(reducer.expression.trimmedDescription)).lifted(
                keyPath: \\State.\(stateMember),
                prism: ReduxKit.Prism(
                    embed: { Action.\(actionCase)($0) },
                    extract: { action in
                        guard case let .\(actionCase)(featureAction) = action else { return nil }
                        return featureAction
                    }
                )
            )
            """
        }

        return [
            """
            private var featureReducers: ReduxKit.CombinedReducer<State, Action> {
                ReduxKit.CombinedReducer(reducers: \(raw: reducers.joined(separator: ",\n")))
            }
            """
        ]
    }

    private static func identifier(in expression: ExprSyntax, label: String) throws -> String {
        guard let literal = expression.as(StringLiteralExprSyntax.self),
              literal.segments.count == 1,
              let segment = literal.segments.first?.as(StringSegmentSyntax.self),
              let first = segment.content.text.first,
              first.isASCII, first.isLetter || first == "_",
              segment.content.text.allSatisfy({
                  $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_")
              }),
              segment.content.text != "_"
        else {
            throw MacroExpansionErrorMessage("\(label) must be a literal Swift identifier")
        }
        return "`\(segment.content.text)`"
    }
}
