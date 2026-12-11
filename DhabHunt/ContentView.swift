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
        view.backgroundColor = UIColor(red: 0.62, green: 0.82, blue: 0.96, alpha: 1)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
    }
}

struct JoystickView: View {
    let controller: GameController
    @State private var knobOffset = CGSize.zero

    private let radius: CGFloat = 54

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.black.opacity(0.26))
                .frame(width: radius * 2, height: radius * 2)
                .overlay(Circle().stroke(Color.white.opacity(0.55), lineWidth: 2))
            Circle()
                .fill(Color.white.opacity(0.88))
                .frame(width: 56, height: 56)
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

/// North-up minimap: zones, roads, dhabs and the player arrow.
struct MinimapView: View {
    let controller: GameController

    private let size: CGFloat = 118
    private let worldHalf: Float = 190

    private func point(x: Float, z: Float) -> CGPoint {
        let nx = CGFloat((x + worldHalf) / (worldHalf * 2))
        let nz = CGFloat((z + worldHalf) / (worldHalf * 2))
        return CGPoint(x: nx * size, y: nz * size)
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(red: 0.93, green: 0.79, blue: 0.55).opacity(0.92))
            // Oasis
            Circle()
                .fill(Color(red: 0.3, green: 0.62, blue: 0.8))
                .frame(width: 22, height: 17)
                .position(point(x: -100, z: -75))
            Circle()
                .fill(Color.green.opacity(0.55))
                .frame(width: 34, height: 28)
                .position(point(x: -100, z: -75))
            // Village
            RoundedRectangle(cornerRadius: 4)
                .fill(Color(red: 0.85, green: 0.62, blue: 0.42))
                .frame(width: 24, height: 24)
                .position(point(x: 0, z: 70))
            // Mountains strip (north)
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(red: 0.6, green: 0.5, blue: 0.44).opacity(0.85))
                .frame(width: size * 0.92, height: 13)
                .position(x: size / 2, y: 9)
            // Roads
            Rectangle()
                .fill(Color.gray.opacity(0.85))
                .frame(width: 4, height: size)
                .position(point(x: 0, z: 0))
            Rectangle()
                .fill(Color.gray.opacity(0.85))
                .frame(width: size, height: 4)
                .position(point(x: 0, z: 70))
            // Dhabs
            ForEach(controller.mapDhabs) { dot in
                Circle()
                    .fill(dot.isGolden ? Color.yellow : Color.orange)
                    .frame(width: dot.isGolden ? 7 : 5.5, height: dot.isGolden ? 7 : 5.5)
                    .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 0.7))
                    .position(point(x: dot.x, z: dot.z))
            }
            // Player arrow (heading 0 = +Z = down on a north-up map).
            Image(systemName: "location.north.fill")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.6), radius: 2)
                .rotationEffect(.radians(Double(controller.mapHeading) + Double.pi))
                .position(point(x: controller.mapPlayerX, z: controller.mapPlayerZ))
            Text("ش")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.6), radius: 2)
                .position(x: size / 2, y: 11)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 2.5))
        .shadow(radius: 5)
    }
}

/// Button that reports press-and-hold, for driving controls.
struct HoldButton: View {
    let icon: String
    let label: String
    let color: Color
    let size: CGFloat
    let onPress: (Bool) -> Void
    @State private var pressed = false

    var body: some View {
        VStack(spacing: 1) {
            Image(systemName: icon)
                .font(.system(size: size * 0.34, weight: .bold))
            if !label.isEmpty {
                Text(label)
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
            }
        }
        .foregroundColor(.white)
        .frame(width: size, height: size)
        .background(color.opacity(pressed ? 1 : 0.82))
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 2.5))
        .shadow(radius: 5)
        .scaleEffect(pressed ? 0.94 : 1)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !pressed {
                        pressed = true
                        onPress(true)
                    }
                }
                .onEnded { _ in
                    pressed = false
                    onPress(false)
                }
        )
    }
}

struct ContentView: View {
    @StateObject private var controller = GameController()
    @State private var lastCameraDrag = CGSize.zero

    var body: some View {
        ZStack {
            GameSceneView(controller: controller)
                .ignoresSafeArea()
                .simultaneousGesture(cameraDragGesture)

            VStack {
                hudBar
                if controller.phase == .playing && !controller.missionTitle.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "flag.fill")
                            .foregroundColor(.yellow)
                        Text(controller.missionTitle)
                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                            .lineLimit(1)
                            .fixedSize()
                        Text(controller.missionProgress)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundColor(.yellow)
                            .lineLimit(1)
                            .fixedSize()
                        if controller.wantedStars > 0 {
                            Text(String(repeating: "★", count: controller.wantedStars))
                                .font(.system(size: 15, weight: .heavy))
                                .foregroundColor(.red)
                        }
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.45))
                    .clipShape(Capsule())
                }
                HStack(alignment: .top) {
                    if controller.phase == .playing {
                        MinimapView(controller: controller)
                            .scaleEffect(0.82)
                            .frame(width: 98, height: 98)
                    }
                    Spacer()
                    if controller.phase == .playing {
                        VStack(alignment: .leading, spacing: 7) {
                            chip(icon: "wrench.and.screwdriver.fill",
                                 text: controller.weaponName + (controller.ammoText.isEmpty ? "" : "  " + controller.ammoText))
                            if controller.inVehicle {
                                chip(icon: "gauge.with.needle.fill", text: "\(controller.speedKmh) كم/س")
                                chip(icon: "fuelpump.fill", text: "بنزين \(controller.fuelPercent)٪")
                            }
                        }
                    }
                }
                Spacer()
                if controller.phase == .playing {
                    controlsBar
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            if !controller.catchMessage.isEmpty && controller.phase == .playing {
                Text(controller.catchMessage)
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundColor(.yellow)
                    .shadow(color: .black.opacity(0.55), radius: 3, x: 0, y: 2)
                    .id(controller.catchMessageID)
                    .transition(.scale.combined(with: .opacity))
                    .offset(y: -110)
                    .allowsHitTesting(false)
            }

            if !controller.zoneName.isEmpty && controller.phase == .playing {
                VStack {
                    Spacer()
                    Text(controller.zoneName)
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                        .shadow(color: .black.opacity(0.65), radius: 4, x: 0, y: 2)
                        .id(controller.zoneMessageID)
                        .transition(.opacity)
                        .padding(.bottom, 168)
                }
                .allowsHitTesting(false)
            }

            if controller.phase == .ready {
                startOverlay
            } else if controller.phase == .paused {
                pauseOverlay
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .animation(.easeOut(duration: 0.25), value: controller.catchMessageID)
        .animation(.easeInOut(duration: 0.4), value: controller.zoneMessageID)
    }

    private var cameraDragGesture: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { value in
                let dx = value.translation.width - lastCameraDrag.width
                let dy = value.translation.height - lastCameraDrag.height
                lastCameraDrag = value.translation
                controller.cameraYaw -= Float(dx) * 0.0055
                let newPitch = controller.cameraPitch + Float(dy) * 0.0035
                controller.cameraPitch = min(max(newPitch, 0.16), 0.95)
            }
            .onEnded { _ in
                lastCameraDrag = .zero
            }
    }

    // MARK: HUD (single row, nothing wraps or clips)

    private func chip(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
            Text(text)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundColor(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.black.opacity(0.4))
        .clipShape(Capsule())
    }

    private var hudBar: some View {
        HStack(spacing: 7) {
            chip(icon: "star.fill", text: "\(controller.score)")
            chip(icon: "hare.fill", text: "\(controller.caught)")
            chip(icon: "dollarsign.circle.fill", text: "\(controller.coins)")
            chip(icon: "chart.bar.fill", text: "مستوى \(controller.level)")
            Spacer(minLength: 4)
            if controller.phase == .playing || controller.phase == .paused {
                Button(action: { controller.togglePause() }) {
                    Image(systemName: controller.phase == .paused ? "play.fill" : "pause.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 42, height: 42)
                        .background(Color.black.opacity(0.4))
                        .clipShape(Circle())
                }
            }
        }
    }

    private var controlsBar: some View {
        Group {
            if controller.inVehicle {
                drivingControls
            } else {
                onFootControls
            }
        }
        .padding(.bottom, 2)
    }

    private var onFootControls: some View {
        HStack(alignment: .bottom) {
            JoystickView(controller: controller)
            Spacer()
            if !controller.nearVehicleName.isEmpty {
                Button(action: { controller.toggleVehicle() }) {
                    VStack(spacing: 1) {
                        Image(systemName: "car.fill")
                            .font(.system(size: 26, weight: .bold))
                        Text("اركب")
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                        Text(controller.nearVehicleName)
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .foregroundColor(.white)
                    .frame(width: 84, height: 84)
                    .background(Color.blue.opacity(0.9))
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 2.5))
                    .shadow(radius: 5)
                }
                Spacer()
            }
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button(action: { controller.setSprinting(!controller.isSprinting) }) {
                        VStack(spacing: 1) {
                            Image(systemName: "figure.run")
                                .font(.system(size: 22, weight: .bold))
                            Text("ركض")
                                .font(.system(size: 12, weight: .heavy, design: .rounded))
                        }
                        .foregroundColor(.white)
                        .frame(width: 66, height: 66)
                        .background(controller.isSprinting
                                    ? Color.green.opacity(0.92)
                                    : Color.black.opacity(0.42))
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 2.5))
                        .shadow(radius: 5)
                    }
                    Button(action: { controller.cycleWeapon() }) {
                        VStack(spacing: 1) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 22, weight: .bold))
                            Text("سلاح")
                                .font(.system(size: 12, weight: .heavy, design: .rounded))
                        }
                        .foregroundColor(.white)
                        .frame(width: 66, height: 66)
                        .background(Color.black.opacity(0.42))
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 2.5))
                        .shadow(radius: 5)
                    }
                    if controller.weaponName != "شبكة" {
                        Button(action: { controller.reloadWeapon() }) {
                            VStack(spacing: 1) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 22, weight: .bold))
                                Text("تعبئة")
                                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                            }
                            .foregroundColor(.white)
                            .frame(width: 66, height: 66)
                            .background(Color.black.opacity(0.42))
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 2.5))
                            .shadow(radius: 5)
                        }
                    }
                }
                Button(action: { controller.attemptCatch() }) {
                    VStack(spacing: 2) {
                        Image(systemName: "scope")
                            .font(.system(size: 30, weight: .bold))
                        Text(controller.weaponName == "شبكة" ? "صيد" : "إطلاق")
                            .font(.system(size: 17, weight: .heavy, design: .rounded))
                    }
                    .foregroundColor(.white)
                    .frame(width: 92, height: 92)
                    .background(Color.orange.opacity(0.94))
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 3))
                    .shadow(radius: 6)
                }
            }
        }
    }

    private var drivingControls: some View {
        HStack(alignment: .bottom) {
            // Pedals (screen-right cluster in landscape).
            HStack(alignment: .bottom, spacing: 14) {
                HoldButton(icon: "hand.raised.fill", label: "يد", color: .purple, size: 72) { pressed in
                    controller.handbrakePressed = pressed
                }
                HoldButton(icon: "arrow.down.to.line", label: "فرامل", color: .red, size: 84) { pressed in
                    controller.brakePressed = pressed
                }
                HoldButton(icon: "arrow.up.to.line", label: "بنزين", color: .green, size: 96) { pressed in
                    controller.gasPressed = pressed
                }
            }
            Button(action: { controller.toggleVehicle() }) {
                VStack(spacing: 1) {
                    Image(systemName: "figure.walk")
                        .font(.system(size: 24, weight: .bold))
                    Text("انزل")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                }
                .foregroundColor(.white)
                .frame(width: 76, height: 76)
                .background(Color.blue.opacity(0.9))
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 2.5))
                .shadow(radius: 5)
            }
            Spacer()
            // Steering (screen-left (last in RTL row) cluster in landscape).
            HStack(spacing: 14) {
                HoldButton(icon: "chevron.left", label: "", color: .black, size: 78) { pressed in
                    controller.steerLeftPressed = pressed
                }
                HoldButton(icon: "chevron.right", label: "", color: .black, size: 78) { pressed in
                    controller.steerRightPressed = pressed
                }
            }
            Spacer()
        }
    }

    // MARK: Overlays

    private func panel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(spacing: 15) {
                content()
            }
            .padding(24)
        }
        .frame(maxWidth: 440)
        .background(Color(red: 0.16, green: 0.11, blue: 0.07).opacity(0.9))
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.orange.opacity(0.65), lineWidth: 2))
        .shadow(radius: 14)
        .padding(.horizontal, 16)
        .padding(.vertical, 30)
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
                upgradeButton(title: "مشي", icon: "figure.walk",
                              level: controller.speedLevel,
                              cost: controller.upgradeCost(forLevel: controller.speedLevel)) {
                    controller.buySpeedUpgrade()
                }
                upgradeButton(title: "شبكة", icon: "scope",
                              level: controller.netLevel,
                              cost: controller.upgradeCost(forLevel: controller.netLevel)) {
                    controller.buyNetUpgrade()
                }
                upgradeButton(title: "ركض", icon: "figure.run",
                              level: controller.sprintLevel,
                              cost: controller.upgradeCost(forLevel: controller.sprintLevel)) {
                    controller.buySprintUpgrade()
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
                    .lineLimit(1)
                    .fixedSize()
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
            Text("عالم مفتوح")
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundColor(.yellow)
            Text("تجول بحرية في بر واسع: قرية واستراحة، واحة بنخيل، كثبان ذهبية، جبال وهضاب، وطريق يربطها كلها. تتبع الضبان بالخريطة والسهم البرتقالي، واصطدها بالشبكة قبل ما تهرب لجحورها. الضب الذهبي نادر ويسوى كثير!")
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 6) {
                Label("العصا للمشي، وادفعها للآخر أو زر ركض للركض", systemImage: "gamecontroller.fill")
                Label("اسحب الشاشة لتدوير الكاميرا حولك", systemImage: "rotate.3d")
                Label("الخريطة المصغرة تدلك على الضبان والمناطق", systemImage: "map.fill")
                Label("قرّب من الضب واضغط زر الصيد، بدون مؤقّت", systemImage: "scope")
                Label("اركب السيارات بالقرية وقدها، وبدّل بين الشبكة والبندقية", systemImage: "car.fill")
                Label("أنجز مهمات الصيد والتوصيل والمطلوبين واكسب عملات", systemImage: "flag.fill")
            }
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundColor(.white.opacity(0.92))
            if controller.bestScore > 0 {
                Text("أفضل نتيجة: \(controller.bestScore)")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(.yellow)
            }
            bigButton(title: "ابدأ التجول والصيد", icon: "play.fill") {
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
            Text("نقاطك: \(controller.score) • صدت: \(controller.caught) • مستوى: \(controller.level)")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .lineLimit(1)
                .fixedSize()
            bigButton(title: "كمّل التجول", icon: "play.fill") {
                controller.togglePause()
            }
            Button(action: { controller.restart() }) {
                Text("ابدأ من جديد من القرية")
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
}
