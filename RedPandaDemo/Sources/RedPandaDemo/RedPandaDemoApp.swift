import SwiftUI
import AppKit

enum PandaAnimation: String, CaseIterable, Identifiable {
    case idle
    case run
    case jump
    case happy
    case sleep

    var id: String { rawValue }

    var label: String {
        switch self {
        case .idle: return "대기"
        case .run: return "달리기"
        case .jump: return "점프"
        case .happy: return "기쁨"
        case .sleep: return "낮잠"
        }
    }

    var frameCount: Int {
        switch self {
        case .idle, .run: return 4
        case .jump, .happy, .sleep: return 2
        }
    }

    var fps: Double {
        switch self {
        case .idle: return 5
        case .run: return 9
        case .jump: return 5
        case .happy: return 5
        case .sleep: return 2
        }
    }
}

struct AppleItem: Identifiable {
    let id = UUID()
    var x: CGFloat
    var y: CGFloat
    var vy: CGFloat = 0
}

struct HeartItem: Identifiable {
    let id = UUID()
    var x: CGFloat
    var y: CGFloat
    var life: Double = 1.0
}

@MainActor
final class SpriteStore {
    static let shared = SpriteStore()
    private var cache: [String: NSImage] = [:]

    init() {
        for anim in PandaAnimation.allCases {
            for idx in 0..<anim.frameCount {
                let name = "\(anim.rawValue)_\(idx)"
                if let url = Bundle.module.url(
                    forResource: name,
                    withExtension: "png",
                    subdirectory: "Sprites"
                ), let img = NSImage(contentsOf: url) {
                    cache[name] = img
                }
            }
        }
    }

    func image(for anim: PandaAnimation, frame: Int) -> NSImage? {
        cache["\(anim.rawValue)_\(frame % anim.frameCount)"]
    }
}

@MainActor
final class RedPandaStageModel: ObservableObject {
    static let stageWidth: CGFloat = 480
    static let stageHeight: CGFloat = 320
    static let groundY: CGFloat = 264
    static let spriteSize: CGFloat = 96

    @Published var x: CGFloat = 180
    @Published var y: CGFloat = 264
    @Published var facingRight: Bool = true
    @Published var state: PandaAnimation = .run
    @Published var forcedMode: PandaAnimation? = nil
    @Published var frameIndex: Int = 0
    @Published var isNight: Bool = false
    @Published var apples: [AppleItem] = [AppleItem(x: 385, y: 250)]
    @Published var hearts: [HeartItem] = []
    @Published var cloudOffsets: [CGFloat] = [52, 210, 356]
    @Published var butterflyX: CGFloat = 340
    @Published var butterflyY: CGFloat = 155
    @Published var butterflyFlap: Bool = false

    private var vy: CGFloat = 0
    private var aiTimer: Double = 2.0
    private var frameTimer: Double = 0
    private var phase: Double = 0
    private var lastTick: Date = .now

    func tick(now: Date) {
        let dt = min(0.05, max(0, now.timeIntervalSince(lastTick)))
        lastTick = now
        guard dt > 0 else { return }

        // Clouds
        for i in cloudOffsets.indices {
            cloudOffsets[i] += 10 * dt
            if cloudOffsets[i] > Self.stageWidth + 20 {
                cloudOffsets[i] = -80
            }
        }

        // Butterfly
        phase += dt * 4.5
        butterflyX += cos(phase * 0.45) * 28 * dt
        butterflyY = 155 + sin(phase * 1.4) * 22
        if butterflyX < 24 { butterflyX = Self.stageWidth - 24 }
        if butterflyX > Self.stageWidth - 24 { butterflyX = 24 }
        butterflyFlap = Int(phase * 2) % 2 == 0

        // Apples gravity
        for i in apples.indices {
            if apples[i].y < Self.groundY - 14 {
                apples[i].vy += 420 * dt
                apples[i].y = min(Self.groundY - 14, apples[i].y + apples[i].vy * dt)
                if apples[i].y >= Self.groundY - 14 {
                    apples[i].vy = 0
                }
            }
        }

        // Hearts
        for i in hearts.indices {
            hearts[i].y -= 28 * dt
            hearts[i].life -= dt * 0.9
        }
        hearts.removeAll { $0.life <= 0 }

        // AI or manual mode
        if let forced = forcedMode {
            state = forced
            if forced == .run {
                x += (facingRight ? 1 : -1) * 85 * dt
                if x > Self.stageWidth - Self.spriteSize - 14 { facingRight = false }
                if x < 14 { facingRight = true }
            } else if forced == .jump && y >= Self.groundY {
                vy = -210
            }
        } else {
            if let firstApple = apples.first, state != .happy {
                let center = x + Self.spriteSize / 2
                let dist = firstApple.x - center
                if abs(dist) > 18 {
                    facingRight = dist > 0
                    x += (facingRight ? 1 : -1) * 92 * dt
                    if y >= Self.groundY { state = .run }
                } else if firstApple.y >= Self.groundY - 16 {
                    apples.removeFirst()
                    state = .happy
                    aiTimer = 1.5
                    vy = -135
                    hearts.append(HeartItem(x: center, y: y - 76))
                }
            } else {
                aiTimer -= dt
                if state == .run {
                    x += (facingRight ? 1 : -1) * 72 * dt
                    if x < 14 { x = 14; facingRight = true }
                    if x > Self.stageWidth - Self.spriteSize - 14 {
                        x = Self.stageWidth - Self.spriteSize - 14
                        facingRight = false
                    }
                }
                if aiTimer <= 0 && y >= Self.groundY {
                    let r = Double.random(in: 0..<1)
                    if r < 0.45 {
                        state = .run
                        facingRight = Bool.random()
                        aiTimer = Double.random(in: 2.0...4.0)
                    } else if r < 0.70 {
                        state = .idle
                        aiTimer = Double.random(in: 1.5...2.8)
                    } else if r < 0.85 {
                        vy = -215
                        state = .jump
                        aiTimer = 1.2
                    } else {
                        state = .sleep
                        aiTimer = Double.random(in: 2.5...4.2)
                    }
                }
            }
        }

        // Gravity
        if y < Self.groundY || vy < 0 {
            vy += 580 * dt
            y += vy * dt
            if y >= Self.groundY {
                y = Self.groundY
                vy = 0
                if forcedMode == nil && state == .jump {
                    state = .idle
                }
            }
        }

        x = max(8, min(Self.stageWidth - Self.spriteSize - 8, x))

        // Frame stepping
        frameTimer += dt
        if state == .jump {
            frameIndex = vy < 0 ? 0 : 1
        } else if frameTimer >= 1.0 / state.fps {
            frameTimer = 0
            frameIndex = (frameIndex + 1) % state.frameCount
        }
    }

    func handleTap(at point: CGPoint) {
        let center = CGPoint(x: x + Self.spriteSize / 2, y: y - Self.spriteSize / 2)
        if hypot(point.x - center.x, point.y - center.y) < 52 {
            state = .happy
            aiTimer = 1.6
            vy = -140
            hearts.append(HeartItem(x: center.x, y: center.y - 24))
        } else {
            dropApple(at: point.x)
        }
    }

    func dropApple(at posX: CGFloat? = nil) {
        let targetX = max(36, min(Self.stageWidth - 36, posX ?? CGFloat.random(in: 80...400)))
        apples.append(AppleItem(x: targetX, y: 36))
        if apples.count > 3 { apples.removeFirst() }
    }
}

struct RedPandaStageView: View {
    @ObservedObject var model: RedPandaStageModel

    var body: some View {
        TimelineView(.animation) { timeline in
            ZStack(alignment: .topLeading) {
                backgroundLayer
                fenceLayer
                groundLayer

                // Apples
                ForEach(model.apples) { apple in
                    PixelAppleView()
                        .position(x: apple.x, y: apple.y)
                }

                // Butterfly
                PixelButterflyView(flap: model.butterflyFlap)
                    .position(x: model.butterflyX, y: model.butterflyY)

                // Shadow
                let jumpH = max(0, RedPandaStageModel.groundY - model.y)
                let shadowW = max(24, 52 - jumpH * 0.25)
                Rectangle()
                    .fill(Color.black.opacity(0.22))
                    .frame(width: shadowW, height: 6)
                    .position(x: model.x + RedPandaStageModel.spriteSize / 2, y: RedPandaStageModel.groundY + 6)

                // Red Panda Sprite (crisp 8-bit nearest-neighbor)
                if let nsImg = SpriteStore.shared.image(for: model.state, frame: model.frameIndex) {
                    Image(nsImage: nsImg)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: RedPandaStageModel.spriteSize, height: RedPandaStageModel.spriteSize)
                        .scaleEffect(x: model.facingRight ? 1 : -1, y: 1)
                        .position(
                            x: model.x + RedPandaStageModel.spriteSize / 2,
                            y: model.y - RedPandaStageModel.spriteSize / 2 + 12
                        )
                }

                // Hearts
                ForEach(model.hearts) { heart in
                    Text("♥")
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(red: 1.0, green: 0.36, blue: 0.48))
                        .opacity(max(0, heart.life))
                        .position(x: heart.x, y: heart.y)
                }

                // Status Pill
                Text("상태: \(model.state.label) · \(model.state.rawValue)_\(model.frameIndex % model.state.frameCount)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            .frame(width: RedPandaStageModel.stageWidth, height: RedPandaStageModel.stageHeight)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture { location in
                model.handleTap(at: location)
            }
            .onChange(of: timeline.date) { _, newDate in
                model.tick(now: newDate)
            }
        }
    }

    private var backgroundLayer: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                Rectangle().fill(model.isNight ? Color(hex: 0x12172B) : Color(hex: 0x7FD4FF)).frame(height: 110)
                Rectangle().fill(model.isNight ? Color(hex: 0x1B2442) : Color(hex: 0xA8E4FF)).frame(height: 80)
                Rectangle().fill(model.isNight ? Color(hex: 0x243154) : Color(hex: 0xD2F3FF)).frame(height: 74)
                Spacer(minLength: 0)
            }

            if model.isNight {
                ForEach(Array([(42,32),(118,56),(194,24),(272,62),(340,28),(418,48)].enumerated()), id: \.offset) { _, pt in
                    Rectangle()
                        .fill(Color(hex: 0xFFF2B2))
                        .frame(width: 4, height: 4)
                        .offset(x: CGFloat(pt.0), y: CGFloat(pt.1))
                }
            }

            // Pixel Clouds
            let cloudColor = model.isNight ? Color(hex: 0x2F3B5E) : Color.white
            ForEach(Array(model.cloudOffsets.enumerated()), id: \.offset) { idx, cx in
                let cy: CGFloat = idx == 0 ? 34 : (idx == 1 ? 54 : 28)
                let cw: CGFloat = idx == 0 ? 66 : (idx == 1 ? 50 : 72)
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(cloudColor).frame(width: cw, height: 12).offset(y: 8)
                    Rectangle().fill(cloudColor).frame(width: cw - 24, height: 12).offset(x: 12)
                }
                .offset(x: cx, y: cy)
            }

            // Hills
            Rectangle()
                .fill(model.isNight ? Color(hex: 0x24423F) : Color(hex: 0x7CC96B))
                .frame(width: 480, height: 64)
                .offset(y: 204)
            Rectangle()
                .fill(model.isNight ? Color(hex: 0x1C3634) : Color(hex: 0x5FB354))
                .frame(width: 480, height: 42)
                .offset(y: 222)
        }
    }

    private var fenceLayer: some View {
        let color = model.isNight ? Color(hex: 0x4F3A2E) : Color(hex: 0x9C6B43)
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(color).frame(width: 144, height: 6).offset(x: 40, y: 224)
            Rectangle().fill(color).frame(width: 144, height: 6).offset(x: 40, y: 238)
            ForEach(0..<6, id: \.self) { i in
                Rectangle().fill(color).frame(width: 8, height: 42).offset(x: CGFloat(48 + i * 24), y: 214)
            }
        }
    }

    private var groundLayer: some View {
        VStack(spacing: 0) {
            Spacer()
            Rectangle().fill(model.isNight ? Color(hex: 0x274A38) : Color(hex: 0x6FC253)).frame(height: 10)
            Rectangle().fill(model.isNight ? Color(hex: 0x5E493C) : Color(hex: 0xD9A973)).frame(height: 36)
            Rectangle().fill(model.isNight ? Color(hex: 0x203D30) : Color(hex: 0x56A847)).frame(height: 22)
        }
    }
}

struct PixelAppleView: View {
    var body: some View {
        ZStack {
            Rectangle().fill(Color(hex: 0xD9383A)).frame(width: 14, height: 12)
            Rectangle().fill(Color(hex: 0xE8484A)).frame(width: 10, height: 14)
            Rectangle().fill(Color(hex: 0xFF9E9E)).frame(width: 3, height: 3).offset(x: -2, y: -2)
            Rectangle().fill(Color(hex: 0x5C3B24)).frame(width: 3, height: 4).offset(y: -8)
            Rectangle().fill(Color(hex: 0x52B752)).frame(width: 5, height: 3).offset(x: 4, y: -8)
        }
    }
}

struct PixelButterflyView: View {
    let flap: Bool
    var body: some View {
        ZStack {
            Rectangle().fill(Color(hex: 0x3A261C)).frame(width: 4, height: 8)
            Rectangle()
                .fill(flap ? Color(hex: 0xFFD447) : Color(hex: 0xFFBE2E))
                .frame(width: flap ? 8 : 4, height: flap ? 8 : 6)
                .offset(x: flap ? -6 : -4, y: flap ? -2 : 0)
            Rectangle()
                .fill(flap ? Color(hex: 0xFFD447) : Color(hex: 0xFFBE2E))
                .frame(width: flap ? 8 : 4, height: flap ? 8 : 6)
                .offset(x: flap ? 6 : 4, y: flap ? -2 : 0)
        }
    }
}

struct ContentView: View {
    @StateObject private var model = RedPandaStageModel()

    var body: some View {
        VStack(spacing: 12) {
            RedPandaStageView(model: model)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.white.opacity(0.15), lineWidth: 2)
                )

            HStack(spacing: 6) {
                Button("자율") { model.forcedMode = nil }
                    .buttonStyle(.borderedProminent)
                    .tint(model.forcedMode == nil ? .teal : .gray.opacity(0.4))

                ForEach(PandaAnimation.allCases) { anim in
                    Button(anim.label) {
                        model.forcedMode = anim
                        model.state = anim
                    }
                    .buttonStyle(.bordered)
                    .tint(model.forcedMode == anim ? .teal : nil)
                }

                Spacer()

                Button("사과") { model.dropApple() }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)

                Button(model.isNight ? "낮" : "밤") { model.isNight.toggle() }
                    .buttonStyle(.bordered)
            }
            .controlSize(.small)
        }
        .padding(14)
        .background(Color(hex: 0x161923))
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0
        )
    }
}

@main
struct RedPandaDemoApp: App {
    var body: some Scene {
        WindowGroup("RedPanda 3.5\" Demo") {
            ContentView()
                .frame(width: 508, height: 392)
        }
        .windowResizability(.contentSize)
    }
}
