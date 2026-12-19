import KeychainHelper
import Testing

/// Only the stored representation of the auth method is covered: `KeychainHelper` itself has
/// no store a test could use without touching the real keychain or the whole test process.
struct ImmichAPIAuthMethodTests {
    /// The raw value is what is saved in the keychain; renaming a case would make the app
    /// forget which way an existing user signs in.
    @Test func rawValuesAreStable() {
        #expect(ImmichAPIAuthMethod.apiKey.rawValue == "apiKey")
        #expect(ImmichAPIAuthMethod.emailAndPassword.rawValue == "emailAndPassword")
    }

    @Test func theSettingsPickerOffersBothMethods() {
        #expect(ImmichAPIAuthMethod.allCases == [.apiKey, .emailAndPassword])
    }

    @Test func eachMethodIsIdentifiedByItsRawValue() {
        #expect(ImmichAPIAuthMethod.allCases.allSatisfy { $0.id == $0.rawValue })
    }

    @Test func anUnknownStoredValueIsNotAMethod() {
        #expect(ImmichAPIAuthMethod(rawValue: "oauth") == nil)
    }
}
