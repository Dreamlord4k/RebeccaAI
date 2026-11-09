import RebeccAICore

func actionClaimChecks() -> [(String, Bool)] {
    [
        ("action claim without negation is detected",
         ActionClaimPolicy.claimsPerformed("Файл создала.")),
        ("negated creation is not a claim",
         !ActionClaimPolicy.claimsPerformed("Файл не создавала.")),
        ("negation is scoped to the specific action",
         ActionClaimPolicy.claimsPerformed("Файл создала, но приложение не открыла.")),
        ("failed creation is not a claim",
         !ActionClaimPolicy.claimsPerformed("Не удалось создать файл.")),
    ]
}
