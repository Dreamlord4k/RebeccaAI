import RebeccAICore

func mascotMotionChecks() -> [(String, Bool)] {
    let still = MascotMotion.frame(liveliness: 0, quiet: false, reduceMotion: false, time: 3)
    let quiet = MascotMotion.frame(liveliness: 4, quiet: true, reduceMotion: false, time: 3)
    let reduced = MascotMotion.frame(liveliness: 4, quiet: false, reduceMotion: true, time: 3)
    let low = MascotMotion.frame(liveliness: 1, quiet: false, reduceMotion: false, time: 1)
    let high = MascotMotion.frame(liveliness: 4, quiet: false, reduceMotion: false, time: 1)
    let glitch = MascotMotion.frame(liveliness: 4, quiet: false, reduceMotion: false, time: 45.05)
    let normal = MascotMotion.frame(liveliness: 4, quiet: false, reduceMotion: false, time: 46)
    return [
        ("zero liveliness, quiet and Reduce Motion stop movement", still == quiet && quiet == reduced && still.verticalOffset == 0 && still.glowOpacity == 0),
        ("liveliness controls bounded movement and glow", abs(high.verticalOffset) > abs(low.verticalOffset) && abs(high.verticalOffset) <= 1.5 && high.glowOpacity > low.glowOpacity),
        ("glitch is rare and subtle", glitch.glitchOffset > 0 && glitch.glitchOffset <= 0.65 && normal.glitchOffset == 0),
    ]
}
