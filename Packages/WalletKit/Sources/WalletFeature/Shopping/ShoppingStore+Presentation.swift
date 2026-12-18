import SwiftUI
import WalletDomain

extension ShoppingStore {
    var symbol: String {
        switch self {
        case .grocery: "carrot.fill"
        case .supermarket: "cart.fill"
        }
    }

    var tint: Color {
        switch self {
        case .grocery: .green
        case .supermarket: .blue
        }
    }
}
