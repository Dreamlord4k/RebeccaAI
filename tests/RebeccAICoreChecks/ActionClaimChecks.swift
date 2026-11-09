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
        ("passive creation is a claim",
         ActionClaimPolicy.claimsPerformed("Файл создан.")),
        ("negated passive creation is not a claim",
         !ActionClaimPolicy.claimsPerformed("Файл не создан.")),
        ("passive negation is scoped to the specific action",
         ActionClaimPolicy.claimsPerformed("Файл был создан, но приложение не открыто.")),
        ("passive 'not only' is not negation",
         ActionClaimPolicy.claimsPerformed("Файл не только создан, но и открыт.")),
        ("passive opened/saved forms are claims",
         ActionClaimPolicy.claimsPerformed("Приложение открыто. Заметка сохранена.")),
    ]
}
