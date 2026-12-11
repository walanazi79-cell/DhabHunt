import SceneKit
import SwiftUI

struct GameSceneView: UIViewRepresentable {
    let controller: GameController

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = controller.scene
        view.delegate = controller
        view.isPlaying = true
        view.preferredFramesPerSecond = 60
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = false
        view.backgroundColor = UIColor(red: 0.65, green: 0.82, blue: 0.95, alpha: 1)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
    }
}

struct JoystickView: View {
    let controller: GameController
    @State private var knobOffset = CGSize.zero

    private let radius: CGFloat = 52

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.black.opacity(0.28))
                .frame(width: radius * 2, height: radius * 2)
                .overlay(Circle().stroke(Color.white.opacity(0.55), lineWidth: 2))
            Circle()
                .fill(Color.white.opacity(0.85))
                .frame(width: 54, height: 54)
                .shadow(radius: 4)
                .offset(knobOffset)
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    var dx = value.translation.width
                    var dy = value.translation.height
                    let length = sqrt(dx * dx + dy * dy)
                    if length > radius {
                        dx = dx / length * radius
                        dy = dy / length * radius
                    }
                    knobOffset = CGSize(width: dx, height: dy)
                    controller.moveVector = CGPoint(x: dx / radius, y: dy / radius)
                }
                .onEnded { _ in
                    knobOffset = .zero
                    controller.moveVector = .zero
                }
        )
    }
}

struct ContentView: View {
    @StateObject private var controller = GameController()
    @State private var lastCameraDrag: CGFloat = 0

    var body: some View {
        ZStack {
            GameSceneView(controller: controller)
                .ignoresSafeArea()
                .simultaneousGesture(cameraDragGesture)

            VStack {
                hudBar
                Spacer()
                if controller.phase == .playing {
                    controlsBar
                }
            }
            .padding()

            if !controller.catchMessage.isEmpty && controller.phase == .playing {
                Text(controller.catchMessage)
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundColor(.yellow)
                    .shadow(color: .black.opacity(0.55), radius: 3, x: 0, y: 2)
                    .id(controller.catchMessageID)
                    .transition(.scale.combined(with: .opacity))
                    .offset(y: -90)
                    .allowsHitTesting(false)
            }

            if controller.phase == .ready {
                startOverlay
            } else if controller.phase == .paused {
                pauseOverlay
            } else if controller.phase == .gameOver {
                gameOverOverlay
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .animation(.easeOut(duration: 0.25), value: controller.catchMessageID)
    }

    private var cameraDragGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                let delta = value.translation.width - lastCameraDrag
                lastCameraDrag = value.translation.width
                controller.cameraYaw -= Float(delta) * 0.006
            }
            .onEnded { _ in
                lastCameraDrag = 0
            }
    }

    // MARK: HUD

    private func chip(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
            Text(text)
                .font(.system(size: 16, weight: .bold, design: .rounded))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(Color.black.opacity(0.38))
        .clipShape(Capsule())
    }

    private var hudBar: some View {
        HStack(spacing: 8) {
            chip(icon: "star.fill", text: "\(controller.score)")
            chip(icon: "timer", text: "\(controller.timeLeft)")
            chip(icon: "hare.fill", text: "\(controller.caught)")
            chip(icon: "chart.bar.fill", text: "مستوى \(controller.level)")
            Spacer()
            if controller.phase == .playing || controller.phase == .paused {
                Button(action: { controller.togglePause() }) {
                    Image(systemName: controller.phase == .paused ? "play.fill" : "pause.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 42, height: 42)
                        .background(Color.black.opacity(0.38))
                        .clipShape(Circle())
                }
            }
        }
    }

    private var controlsBar: some View {
        HStack(alignment: .bottom) {
            JoystickView(controller: controller)
            Spacer()
            Button(action: { controller.attemptCatch() }) {
                VStack(spacing: 2) {
                    Image(systemName: "scope")
                        .font(.system(size: 30, weight: .bold))
                    Text("صيد")
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                }
                .foregroundColor(.white)
                .frame(width: 96, height: 96)
                .background(Color.orange.opacity(0.92))
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 3))
                .shadow(radius: 6)
            }
        }
        .padding(.bottom, 8)
    }

    // MARK: Overlays

    private func panel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 16) {
            content()
        }
        .padding(26)
        .frame(maxWidth: 430)
        .background(Color(red: 0.16, green: 0.11, blue: 0.07).opacity(0.88))
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.orange.opacity(0.65), lineWidth: 2))
        .shadow(radius: 14)
        .padding(.horizontal, 18)
    }

    private func bigButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                Text(title)
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(Color.orange)
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }

    private var upgradeRow: some View {
        VStack(spacing: 10) {
            HStack {
                Image(systemName: "dollarsign.circle.fill")
                    .foregroundColor(.yellow)
                Text("عملاتك: \(controller.coins)")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Spacer()
            }
            HStack(spacing: 10) {
                upgradeButton(title: "سرعة", icon: "wind",
                              level: controller.speedLevel,
                              cost: controller.upgradeCost(forLevel: controller.speedLevel)) {
                    controller.buySpeedUpgrade()
                }
                upgradeButton(title: "شبكة", icon: "scope",
                              level: controller.netLevel,
                              cost: controller.upgradeCost(forLevel: controller.netLevel)) {
                    controller.buyNetUpgrade()
                }
                upgradeButton(title: "وقت +10", icon: "timer",
                              level: controller.timeLevel,
                              cost: controller.upgradeCost(forLevel: controller.timeLevel)) {
                    controller.buyTimeUpgrade()
                }
            }
        }
    }

    private func upgradeButton(title: String,
                               icon: String,
                               level: Int,
                               cost: Int,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .bold))
                Text(title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Text("مستوى \(level) • \(cost)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .opacity(0.85)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(controller.coins >= cost ? Color.green.opacity(0.75) : Color.gray.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .disabled(controller.coins < cost)
    }

    private var startOverlay: some View {
        panel {
            Text("صيد الضبان")
                .font(.system(size: 44, weight: .heavy, design: .rounded))
                .foregroundColor(.orange)
            Text("تسلّل في الصحراء، تتبّع الضبان قبل ما تهرب لجحورها، واصطدها بالشبكة. الضب الذهبي نادر ويسوى كثير!")
                .font(.system(size: 17, weight: .medium, design: .rounded))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 6) {
                Label("حرّك العصا للمشي، واسحب الشاشة لتدوير الكاميرا", systemImage: "gamecontroller.fill")
                Label("قرّب من الضب واضغط زر الصيد", systemImage: "scope")
                Label("عندك 90 ثانية، وكل 5 ضبان ترفع المستوى", systemImage: "timer")
            }
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundColor(.white.opacity(0.92))
            if controller.bestScore > 0 {
                Text("أفضل نتيجة: \(controller.bestScore)")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(.yellow)
            }
            bigButton(title: "ابدأ الصيد", icon: "play.fill") {
                controller.startGame()
            }
            upgradeRow
        }
    }

    private var pauseOverlay: some View {
        panel {
            Text("إيقاف مؤقت")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .foregroundColor(.orange)
            Text("نقاطك: \(controller.score) • صدت: \(controller.caught)")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundColor(.white)
            bigButton(title: "كمّل اللعب", icon: "play.fill") {
                controller.togglePause()
            }
            Button(action: { controller.restart() }) {
                Text("ابدأ من جديد")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Color.white.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            upgradeRow
        }
    }

    private var gameOverOverlay: some View {
        panel {
            Text("انتهى الوقت!")
                .font(.system(size: 38, weight: .heavy, design: .rounded))
                .foregroundColor(.orange)
            VStack(spacing: 6) {
                Text("نقاطك: \(controller.score)")
                Text("صدت: \(controller.caught) ضب")
                Text("وصلت للمستوى: \(controller.level)")
                Text("أفضل نتيجة: \(max(controller.bestScore, controller.score))")
                    .foregroundColor(.yellow)
            }
            .font(.system(size: 19, weight: .bold, design: .rounded))
            .foregroundColor(.white)
            bigButton(title: "العب مرة ثانية", icon: "arrow.counterclockwise") {
                controller.restart()
            }
            upgradeRow
        }
    }
}
