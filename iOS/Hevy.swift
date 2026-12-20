import Core
import SwiftUI

func hevyMessage(for error: Error) -> LocalizedStringKey {
    switch error as? HevyError {
    case .unauthorized: "Hevy refused the API key. Check it in Settings; Hevy Pro is required."
    case .rateLimited: "Too many requests to Hevy. Try again in a few minutes."
    case .routineLimit: "Your Hevy account has reached its limit of routines."
    case .missingTemplate(let names): "Not sent: these exercises are not linked to Hevy: \(names.joined(separator: ", "))."
    case .server(let code): "Hevy returned error \(code)."
    case .invalidResponse: "Hevy sent an unexpected response."
    case nil: "No connection to Hevy."
    }
}

extension Library {
    /// nil when it worked.
    func sendToHevy(_ workout: CompletedWorkout) async -> LocalizedStringKey? {
        guard let key = Keychain.read() else { return "Add your Hevy API key in Settings first." }
        do {
            try await HevyClient(apiKey: key).send(workout)
            markSentToHevy(workout)
            return nil
        } catch is URLError {
            return "The connection failed and the workout may have been saved. Check Hevy before sending again."
        } catch {
            return hevyMessage(for: error)
        }
    }
}

extension View {
    func messageAlert(_ message: Binding<LocalizedStringKey?>) -> some View {
        alert(
            message.wrappedValue.map { Text($0) } ?? Text(verbatim: ""),
            isPresented: Binding { message.wrappedValue != nil } set: { if !$0 { message.wrappedValue = nil } }
        ) {}
    }
}
