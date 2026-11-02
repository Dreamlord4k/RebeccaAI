import Foundation
let valid = OllamaTelemetry(promptTokens: 1024, generatedTokens: 40, generationNanoseconds: 2_000_000_000)
precondition(valid.tokensPerSecond == 20 && valid.promptTokens == 1024)
precondition(OllamaTelemetry(promptTokens: nil, generatedTokens: 5, generationNanoseconds: 0).tokensPerSecond == nil)
precondition(OllamaTelemetry(promptTokens: -1, generatedTokens: -3, generationNanoseconds: -1).tokensPerSecond == nil)
precondition(OllamaTelemetry(promptTokens: -1, generatedTokens: -3, generationNanoseconds: -1).promptTokens == nil)
print("PASS: measured token speed and invalid data")
