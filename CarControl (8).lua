local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local ContextActionService = game:GetService("ContextActionService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local oldGui = playerGui:FindFirstChild("CarControlUI")
if oldGui then
	oldGui:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "CarControlUI"
gui.ResetOnSpawn = false
gui.DisplayOrder = 100
gui.Parent = playerGui

for _, other in ipairs(playerGui:GetChildren()) do
	if other:IsA("ScreenGui") and other:GetAttribute("CarHidden") then
		other:SetAttribute("CarHidden", nil)
		other.Enabled = true
	end
end

local IMAGES = {
	Gas = 120098311560776,
	Reverse = 133996253352255,
	Brake = 87807380191494,
	LockClosed = 96923321649794,
	LockOpen = 128483271447859,
	Horn = 109912592218020,
	Exit = 139585833362690,
	Wheel = 129903201834652,
}

local MAX_WHEEL_ROTATION = 120
local SLIP_PEAK = 0.15
local SLIP_FULL = 1
local KMH = 1.008

local isMobile = UserInputService.TouchEnabled
	and not UserInputService.KeyboardEnabled
	and not UserInputService.GamepadEnabled

local isConsole = UserInputService.GamepadEnabled
	and not UserInputService.KeyboardEnabled

local car, seat, cfg, humanoid
local leftMotor, rightMotor, leftServo, rightServo
local frontHinges = {}
local arb = {}
local tires = {}
local springs = {}
local yawTorque, dragForce, rayParams
local camera, baseFov

local pedal, steerSmooth = 0, 0
local brakeSmooth = 0
local frontBraking = false

local keyboardThrottle, keyboardSteer, keyboardBrake = 0, 0, false
local gamepadThrottle, gamepadReverse, gamepadSteer, gamepadBrake = 0, 0, 0, false
local gasHeld, reverseHeld, brakeHeld = false, false, false
local wheelRotation, wheelTouch, lastTouchAngle = 0, nil, 0

local ui = {}
local wheelImage
local speedFrame, speedLabel
local lastKmh = -1

local function approach(current, target, delta)
	if current < target then
		return math.min(current + delta, target)
	end
	return math.max(current - delta, target)
end

local function exitCar()
	if humanoid and car then
		humanoid.Sit = false
	end
end

local function bindDriveKeys()
	ContextActionService:BindActionAtPriority("CarBrake", function(_, state)
		keyboardBrake = state == Enum.UserInputState.Begin
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.Space)

	ContextActionService:BindActionAtPriority("CarNoJump", function()
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.ButtonA)
end

local function unbindDriveKeys()
	ContextActionService:UnbindAction("CarBrake")
	ContextActionService:UnbindAction("CarNoJump")
end

unbindDriveKeys()

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end

	if input.KeyCode == Enum.KeyCode.W then
		keyboardThrottle = 1
	elseif input.KeyCode == Enum.KeyCode.S then
		keyboardThrottle = -1
	elseif input.KeyCode == Enum.KeyCode.A then
		keyboardSteer = -1
	elseif input.KeyCode == Enum.KeyCode.D then
		keyboardSteer = 1
	elseif input.KeyCode == Enum.KeyCode.Space then
		keyboardBrake = true
	elseif input.KeyCode == Enum.KeyCode.ButtonB then
		gamepadBrake = true
	elseif input.KeyCode == Enum.KeyCode.ButtonX or input.KeyCode == Enum.KeyCode.F then
		exitCar()
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.W then
		if keyboardThrottle == 1 then
			keyboardThrottle = 0
		end
	elseif input.KeyCode == Enum.KeyCode.S then
		if keyboardThrottle == -1 then
			keyboardThrottle = 0
		end
	elseif input.KeyCode == Enum.KeyCode.A then
		if keyboardSteer == -1 then
			keyboardSteer = 0
		end
	elseif input.KeyCode == Enum.KeyCode.D then
		if keyboardSteer == 1 then
			keyboardSteer = 0
		end
	elseif input.KeyCode == Enum.KeyCode.Space then
		keyboardBrake = false
	elseif input.KeyCode == Enum.KeyCode.ButtonB then
		gamepadBrake = false
	end
end)

local function getTrigger(keyCode)
	local state = UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1)
	for _, input in ipairs(state) do
		if input.KeyCode == keyCode then
			return math.clamp(math.abs(input.Position.Z), 0, 1)
		end
	end
	return 0
end

local function updateGamepad()
	gamepadThrottle = getTrigger(Enum.KeyCode.ButtonR2)
	gamepadReverse = getTrigger(Enum.KeyCode.ButtonL2)

	local state = UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1)
	gamepadSteer = 0
	for _, input in ipairs(state) do
		if input.KeyCode == Enum.KeyCode.Thumbstick1 then
			gamepadSteer = math.clamp(input.Position.X, -1, 1)
		end
	end
end

local function isPress(input)
	return input.UserInputType == Enum.UserInputType.Touch
		or input.UserInputType == Enum.UserInputType.MouseButton1
end

local function makeButton(name, imageId, size, position)
	local button = Instance.new("ImageButton")
	button.Name = name
	button.AnchorPoint = Vector2.new(0.5, 0.5)
	button.Size = UDim2.fromOffset(size, size)
	button.Position = position
	button.BackgroundTransparency = 1
	button.AutoButtonColor = false
	button.Image = "rbxassetid://" .. imageId
	button.Visible = false
	button.Parent = gui
	table.insert(ui, button)
	return button
end

local function holdButton(button, onChange)
	button.InputBegan:Connect(function(input)
		if not isPress(input) then
			return
		end
		onChange(true)
		button.ImageTransparency = 0.35
		input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then
				onChange(false)
				button.ImageTransparency = 0
			end
		end)
	end)
end

local function buildUI()
	local viewport = workspace.CurrentCamera
	local H = math.max(viewport and viewport.ViewportSize.Y or 0, 360)
	local S = math.clamp(math.floor(H * 0.17), 60, 110)
	local W = S * 2
	local M = 24
	local gap = 14
	local small = math.floor(S * 0.6)
	local horn = math.floor(S * 0.45)
	local rowY = -(M + W + 12 + small / 2)

	local gas = makeButton("Gas", IMAGES.Gas, S, UDim2.new(1, -(M + S / 2), 1, -(M + S / 2)))
	local reverse = makeButton("Reverse", IMAGES.Reverse, S, UDim2.new(1, -(M + S / 2 + S + gap), 1, -(M + S / 2)))
	local brake = makeButton("Brake", IMAGES.Brake, S, UDim2.new(1, -(M + S / 2 + 2 * (S + gap)), 1, -(M + S / 2)))
	holdButton(gas, function(state) gasHeld = state end)
	holdButton(reverse, function(state) reverseHeld = state end)
	holdButton(brake, function(state) brakeHeld = state end)

	local exit = makeButton("Exit", IMAGES.Exit, small, UDim2.new(0, M + small / 2, 1, rowY))
	exit.Activated:Connect(exitCar)

	makeButton("Lock", IMAGES.LockOpen, small, UDim2.new(0, M + W / 2, 1, rowY))
	makeButton("Horn", IMAGES.Horn, horn, UDim2.new(0, M + W / 2 + small / 2 + 12 + horn / 2, 1, rowY))

	wheelImage = makeButton("SteeringWheel", IMAGES.Wheel, W, UDim2.new(0, M + W / 2, 1, -(M + W / 2)))
	wheelImage.Active = true

	local function touchAngle(position)
		local center = wheelImage.AbsolutePosition + wheelImage.AbsoluteSize / 2
		return math.deg(math.atan2(position.X - center.X, -(position.Y - center.Y)))
	end

	wheelImage.InputBegan:Connect(function(input)
		if isPress(input) and not wheelTouch then
			wheelTouch = input
			lastTouchAngle = touchAngle(input.Position)
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if input == wheelTouch then
			local angle = touchAngle(input.Position)
			local delta = (angle - lastTouchAngle + 180) % 360 - 180
			lastTouchAngle = angle
			wheelRotation = math.clamp(wheelRotation + delta, -MAX_WHEEL_ROTATION, MAX_WHEEL_ROTATION)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input == wheelTouch then
			wheelTouch = nil
		end
	end)
end

local function buildSpeedometer()
	local viewport = workspace.CurrentCamera
	local H = math.max(viewport and viewport.ViewportSize.Y or 0, 360)
	local size = math.clamp(math.floor(H * 0.2), 74, 120)

	speedFrame = Instance.new("Frame")
	speedFrame.Name = "Speedometer"
	speedFrame.AnchorPoint = Vector2.new(0.5, 0)
	speedFrame.Size = UDim2.fromOffset(size, size)
	speedFrame.Position = UDim2.new(0.5, 0, 0, 4)
	speedFrame.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
	speedFrame.BackgroundTransparency = 0.2
	speedFrame.BorderSizePixel = 0
	speedFrame.Visible = false
	speedFrame.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = speedFrame

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Transparency = 0.7
	stroke.Thickness = 1.5
	stroke.Parent = speedFrame

	speedLabel = Instance.new("TextLabel")
	speedLabel.Name = "Speed"
	speedLabel.BackgroundTransparency = 1
	speedLabel.Size = UDim2.new(1, 0, 0.6, 0)
	speedLabel.Position = UDim2.new(0, 0, 0.1, 0)
	speedLabel.Font = Enum.Font.GothamBold
	speedLabel.Text = "0"
	speedLabel.TextColor3 = Color3.new(1, 1, 1)
	speedLabel.TextSize = math.floor(size * 0.46)
	speedLabel.Parent = speedFrame

	local unit = Instance.new("TextLabel")
	unit.Name = "Unit"
	unit.BackgroundTransparency = 1
	unit.Size = UDim2.new(1, 0, 0.22, 0)
	unit.Position = UDim2.new(0, 0, 0.68, 0)
	unit.Font = Enum.Font.Gotham
	unit.Text = "km/h"
	unit.TextColor3 = Color3.fromRGB(170, 170, 175)
	unit.TextSize = math.floor(size * 0.18)
	unit.Parent = speedFrame
end

local function hideOtherGuis()
	for _, other in ipairs(playerGui:GetChildren()) do
		if other:IsA("ScreenGui") and other ~= gui and other.Enabled then
			other:SetAttribute("CarHidden", true)
			other.Enabled = false
		end
	end
end

local function showOtherGuis()
	for _, other in ipairs(playerGui:GetChildren()) do
		if other:IsA("ScreenGui") and other:GetAttribute("CarHidden") then
			other:SetAttribute("CarHidden", nil)
			other.Enabled = true
		end
	end
end

local function setUIVisible(state)
	for _, object in ipairs(ui) do
		object.Visible = state
	end
	if state then
		hideOtherGuis()
	else
		showOtherGuis()
	end
end

if isMobile then
	buildUI()
end
buildSpeedometer()

local function setFrontBrake(on, torque)
	for _, hinge in ipairs(frontHinges) do
		if on then
			if not frontBraking then
				hinge.ActuatorType = Enum.ActuatorType.Motor
			end
			hinge.AngularVelocity = 0
			hinge.MotorMaxTorque = torque
		elseif frontBraking then
			hinge.ActuatorType = Enum.ActuatorType.None
		end
	end
	frontBraking = on
end

local function leave()
	if not car then
		return
	end

	local total = cfg.TotalMass * cfg.BrakePower * cfg.Gravity * cfg.WheelRadius * 0.7
	setFrontBrake(true, total * 0.65 / 2)
	for _, motor in ipairs({ leftMotor, rightMotor }) do
		motor.AngularVelocity = 0
		motor.MotorMaxTorque = total * 0.35 / 2
	end
	leftServo.TargetAngle = 0
	rightServo.TargetAngle = 0
	table.clear(frontHinges)

	for _, item in pairs(arb) do
		item.carrier.Force = Vector3.zero
		item.holder.Force = Vector3.zero
	end
	table.clear(arb)

	for _, tire in ipairs(tires) do
		tire.part.CustomPhysicalProperties = tire.original
	end
	table.clear(tires)

	for _, item in ipairs(springs) do
		item.spring.Damping = item.base
	end
	table.clear(springs)

	if yawTorque then
		yawTorque.Torque = Vector3.zero
		yawTorque = nil
	end
	if dragForce then
		dragForce.Force = Vector3.zero
		dragForce = nil
	end
	if camera and baseFov then
		camera.FieldOfView = baseFov
	end
	baseFov = nil

	car, seat, cfg = nil, nil, nil
	pedal, steerSmooth, brakeSmooth = 0, 0, 0
	wheelRotation, wheelTouch = 0, nil
	gasHeld, reverseHeld, brakeHeld = false, false, false
	lastKmh = -1

	speedFrame.Visible = false
	setUIVisible(false)
	unbindDriveKeys()
end

local function enter(newCar, newSeat)
	if car == newCar then
		return
	end
	leave()

	local waited = 0
	while not newCar:GetAttribute("Ready") and waited < 5 do
		waited += task.wait(0.1)
	end
	if not newCar:GetAttribute("Ready") then
		warn("[CarControl] السيارة ما جهزت — تأكد إن CarScript داخل السيارة وما فيه أخطاء")
		return
	end
	if not humanoid or humanoid.SeatPart ~= newSeat then
		return
	end

	local function find(name)
		return newCar:FindFirstChild(name, true)
	end

	local lm, rm = find("LeftMotor"), find("RightMotor")
	local ls, rs = find("LeftServo"), find("RightServo")
	local hubL, hubR = find("WheelHub_FL"), find("WheelHub_FR")

	if not (lm and rm and ls and rs and hubL and hubR) then
		warn("[CarControl] ناقص جزء من السيارة (المحركات/السيرفو/العجلات)")
		return
	end

	cfg = newCar:GetAttributes()
	car, seat = newCar, newSeat
	leftMotor, rightMotor, leftServo, rightServo = lm, rm, ls, rs

	for _, hub in ipairs({ hubL, hubR }) do
		local hinge = hub:FindFirstChildOfClass("HingeConstraint")
		if hinge then
			hinge.ActuatorType = Enum.ActuatorType.None
			table.insert(frontHinges, hinge)
		end
	end
	frontBraking = false

	yawTorque = find("YawAssistTorque")
	dragForce = find("DragForce")

	rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { newCar, player.Character }

	table.clear(springs)
	table.clear(tires)
	table.clear(arb)
	for _, name in ipairs({ "Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR" }) do
		local spring = find("Spring_" .. name)
		if spring and spring.Attachment0 and spring.Attachment1 then
			table.insert(springs, {
				spring = spring,
				holder = spring.Attachment0.Parent,
				carrier = spring.Attachment1.Parent,
				base = spring.Damping,
				current = spring.Damping,
				factor = 1,
			})
		end

		local wheel = find(name)
		local props = wheel and wheel.CustomPhysicalProperties
		if props then
			local size = wheel.Size
			local dims = { size.X, size.Y, size.Z }
			table.sort(dims)
			table.insert(tires, {
				part = wheel,
				original = props,
				radius = dims[2] / 2,
				factor = 1,
				current = props.Friction,
			})
		end

		local slide = find("Slide_" .. name)
		local carrierForce = find("ARB_C_" .. name)
		local holderForce = find("ARB_H_" .. name)
		if slide and carrierForce and holderForce then
			arb[name] = { slide = slide, carrier = carrierForce, holder = holderForce }
		end
	end

	camera = workspace.CurrentCamera
	baseFov = camera and camera.FieldOfView or nil

	brakeSmooth, lastKmh = 0, -1
	speedFrame.Visible = true
	bindDriveKeys()
	if isMobile then
		setUIVisible(true)
	end
end

local function onCharacter(character)
	humanoid = character:WaitForChild("Humanoid")
	humanoid:GetPropertyChangedSignal("SeatPart"):Connect(function()
		local part = humanoid.SeatPart
		if part and part.Name == "DriveSeat" and part.Parent and part.Parent:IsA("Model") then
			task.spawn(enter, part.Parent, part)
		else
			leave()
		end
	end)
end

player.CharacterAdded:Connect(onCharacter)
if player.Character then
	task.spawn(onCharacter, player.Character)
end

local function updateTire(tire, dt)
	local wheel = tire.part
	local upAxis = seat.CFrame.UpVector
	local velocity = wheel.AssemblyLinearVelocity
	local slipVector = velocity - tire.radius * wheel.AssemblyAngularVelocity:Cross(upAxis)
	slipVector -= upAxis * slipVector:Dot(upAxis)
	local travel = velocity - upAxis * velocity:Dot(upAxis)
	local slip = slipVector.Magnitude / math.max(travel.Magnitude, 3)

	local target = 1
	if slip > SLIP_PEAK then
		target = 1 - (1 - cfg.SlideGrip) * math.min((slip - SLIP_PEAK) / (SLIP_FULL - SLIP_PEAK), 1)
	end
	tire.factor += (target - tire.factor) * math.min(dt * 12, 1)

	local original = tire.original
	local friction = original.Friction * tire.factor
	if math.abs(friction - tire.current) > 0.01 then
		tire.current = friction
		wheel.CustomPhysicalProperties = PhysicalProperties.new(
			original.Density,
			friction,
			original.Elasticity,
			original.FrictionWeight,
			original.ElasticityWeight
		)
	end
end

local function compression(slide, upAxis)
	return (slide.Attachment1.WorldPosition - slide.Attachment0.WorldPosition):Dot(upAxis)
end

local function applyAntiRoll(leftName, rightName, stiffness, upAxis, limit)
	local left, right = arb[leftName], arb[rightName]
	if not (left and right and stiffness) then
		return
	end
	local diff = compression(left.slide, upAxis) - compression(right.slide, upAxis)
	local force = upAxis * math.clamp(diff * stiffness, -limit, limit)
	left.carrier.Force = -force
	left.holder.Force = force
	right.carrier.Force = force
	right.holder.Force = -force
end

local function onGround(upAxis)
	for _, tire in ipairs(tires) do
		if workspace:Raycast(tire.part.Position, -upAxis * (tire.radius + 1), rayParams) then
			return true
		end
	end
	return false
end

local function step(dt)
	if not car or not seat or not cfg then
		return
	end

	local throttleIn, steerIn, brakeIn = 0, 0, false
	if isConsole then
		updateGamepad()
		if gamepadThrottle > 0.05 then
			throttleIn = gamepadThrottle
		elseif gamepadReverse > 0.05 then
			throttleIn = -gamepadReverse
		end
		steerIn = gamepadSteer
		brakeIn = gamepadBrake
	elseif isMobile then
		if not wheelTouch then
			wheelRotation = wheelRotation * math.exp(-8 * dt)
			if math.abs(wheelRotation) < 0.5 then
				wheelRotation = 0
			end
		end
		wheelImage.Rotation = wheelRotation
		throttleIn = (gasHeld and 1 or 0) - (reverseHeld and 1 or 0)
		steerIn = wheelRotation / MAX_WHEEL_ROTATION
		brakeIn = brakeHeld
	else
		throttleIn, steerIn, brakeIn = keyboardThrottle, keyboardSteer, keyboardBrake
	end

	local velocity = seat.AssemblyLinearVelocity
	local forward = seat.CFrame.LookVector
	local upAxis = seat.CFrame.UpVector
	local fwdSpeed = velocity:Dot(forward)
	local speed = math.abs(fwdSpeed)
	local speedKmh = speed * KMH
	local planar = velocity - upAxis * velocity:Dot(upAxis)
	local ratio = math.clamp(speed / cfg.MaxSpeed, 0, 1)

	local kmh = math.floor(planar.Magnitude * KMH + 0.5)
	if kmh ~= lastKmh then
		lastKmh = kmh
		speedLabel.Text = tostring(kmh)
	end

	local accelPedal, brakePedal = 0, 0
	if throttleIn > 0.02 then
		if fwdSpeed < -3 then
			brakePedal = throttleIn
		else
			accelPedal = throttleIn
		end
	elseif throttleIn < -0.02 then
		if fwdSpeed > 3 then
			brakePedal = -throttleIn
		else
			accelPedal = throttleIn
		end
	end
	if brakeIn then
		brakePedal = 1
	end
	if brakePedal > 0 then
		accelPedal = 0
	end

	if accelPedal * pedal < 0 then
		pedal = 0
	end
	pedal = approach(pedal, accelPedal, dt * (accelPedal == 0 and 10 or 5))
	brakeSmooth = approach(brakeSmooth, math.min(brakePedal, 1), dt * (brakePedal > brakeSmooth and 3.5 or 8))

	local decay = 1 - math.min(speedKmh / cfg.SteerDecay, 1 - cfg.MinSteer / 100)
	local rateDecay = 1 - math.min(speedKmh / cfg.SteerDecay, 0.4)
	local steerSpeed, returnSpeed = cfg.SteerSpeed * rateDecay, cfg.ReturnSpeed * rateDecay

	local counter = 0
	if cfg.CounterSteer > 0 and fwdSpeed > 0 and speedKmh > cfg.CSSpeedThresh and math.abs(steerIn) < cfg.CSSteerThresh / 100 then
		counter = velocity:Dot(seat.CFrame.RightVector) / math.max(speedKmh, cfg.CSSpeedThresh) * (cfg.CounterSteer / 100)
	end
	local steerTarget = math.clamp(steerIn + counter, -1, 1)
	local gap = steerTarget - steerSmooth
	local steerRate
	if gap > 0 then
		steerRate = steerSmooth < 0 and returnSpeed or steerSpeed
	else
		steerRate = steerSmooth > 0 and returnSpeed or steerSpeed
	end
	if math.abs(gap) < 0.003 then
		steerSmooth = steerTarget
	else
		local smoothing = math.clamp(math.abs(gap) ^ (1 / cfg.SteerSmoothing), 0, 1)
		steerSmooth = approach(steerSmooth, steerTarget, steerRate * smoothing * dt)
	end

	local innerAngle = math.abs(steerSmooth) * cfg.SteerInner * decay
	local outerAngle = math.abs(steerSmooth) * cfg.SteerOuter * decay
	local turn = steerSmooth >= 0 and 1 or -1
	local steerSign = cfg.InvertSteer and -1 or 1
	local rightAngle = (turn > 0 and innerAngle or outerAngle) * turn
	local leftAngle = (turn > 0 and outerAngle or innerAngle) * turn
	rightServo.TargetAngle = rightAngle * steerSign
	leftServo.TargetAngle = leftAngle * steerSign

	local centerAngle = (innerAngle + outerAngle) / 2
	local leftFactor, rightFactor = 1, 1
	if cfg.Wheelbase > 1 and cfg.Track > 1 and centerAngle > 0.1 then
		local turnRadius = cfg.Wheelbase / math.tan(math.rad(centerAngle))
		local k = math.clamp(cfg.Track / (2 * turnRadius), 0, 0.5)
		if turn > 0 then
			leftFactor, rightFactor = 1 + k, 1 - k
		else
			leftFactor, rightFactor = 1 - k, 1 + k
		end
	end

	local radius, mass, gravity = cfg.WheelRadius, cfg.TotalMass, cfg.Gravity
	local driveSign = cfg.InvertDrive and -1 or 1
	local torque, targetSpeed = 0, 0

	if brakeSmooth > 0.02 then
		local total = mass * cfg.BrakePower * gravity * radius * brakeSmooth
		torque = total * 0.35 / 2
		setFrontBrake(true, total * 0.65 / 2)
	else
		setFrontBrake(false, 0)
		if math.abs(pedal) > 0.01 then
			local dir = pedal > 0 and 1 or -1
			local maxSpeed = dir > 0 and cfg.MaxSpeed or cfg.ReverseSpeed
			local power = 1 - 0.35 * math.clamp(speed / maxSpeed, 0, 1) ^ 4
			torque = mass * cfg.Acceleration * radius / 2 * math.abs(pedal) * power
			targetSpeed = dir * maxSpeed / radius
		else
			torque = mass * cfg.EngineBrake * gravity * radius / 2
		end
	end

	if dragForce then
		local drag = Vector3.zero
		local flat = planar.Magnitude
		if flat > 0.5 then
			drag = -planar.Unit * mass * (cfg.DragDecel * (flat / cfg.MaxSpeed) ^ 2 + cfg.RollingResistance)
		end
		dragForce.Force = drag
	end

	applyAntiRoll("Wheel_FL", "Wheel_FR", cfg.ArbFront, upAxis, mass * gravity * 1.5)
	applyAntiRoll("Wheel_RL", "Wheel_RR", cfg.ArbRear, upAxis, mass * gravity * 1.5)

	for _, tire in ipairs(tires) do
		updateTire(tire, dt)
	end

	for _, item in ipairs(springs) do
		local position = item.spring.Attachment0.WorldPosition
		local relative = (item.carrier.AssemblyLinearVelocity - item.holder:GetVelocityAtPosition(position)):Dot(upAxis)
		local target = relative > 0 and 0.7 or 1.3
		item.factor += (target - item.factor) * math.min(dt * 20, 1)
		local damping = item.base * item.factor
		if math.abs(damping - item.current) > item.base * 0.02 then
			item.current = damping
			item.spring.Damping = damping
		end
	end

	if yawTorque then
		local assist = 0
		if cfg.StabilityAssist > 0 and speedKmh > 30 and cfg.Wheelbase > 1 and onGround(upAxis) then
			local intended = turn * math.rad(centerAngle)
			local desired = -intended * fwdSpeed / cfg.Wheelbase
			local excess = seat.AssemblyAngularVelocity:Dot(upAxis) - desired
			local over = excess - math.clamp(excess, -0.5, 0.5)
			local inertia = mass * (cfg.Wheelbase ^ 2 + cfg.Track ^ 2) / 12
			assist = math.clamp(-over * inertia * 3 * cfg.StabilityAssist, -inertia * 10, inertia * 10)
		end
		yawTorque.Torque = upAxis * assist
	end

	if camera and baseFov then
		local targetFov = baseFov + 12 * ratio ^ 1.5
		camera.FieldOfView += (targetFov - camera.FieldOfView) * math.min(dt * 4, 1)
	end

	leftMotor.MotorMaxTorque = torque
	rightMotor.MotorMaxTorque = torque
	leftMotor.AngularVelocity = driveSign * targetSpeed * leftFactor
	rightMotor.AngularVelocity = driveSign * targetSpeed * rightFactor
end

RunService.Stepped:Connect(function(_, dt)
	step(dt)
end)
