local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")

local car = script.Parent
local seat = car:WaitForChild("DriveSeat")

local REQUIRED_SETTINGS = {
	"MaxSpeed", "ReverseSpeed", "Acceleration", "BrakePower", "EngineBrake",
	"DragDecel", "RollingResistance", "GravComp", "FrontGrip", "RearGrip", "SlideGrip",
	"SteerOuter", "SteerInner", "SteerDecay", "MinSteer", "SteerSpeed", "ReturnSpeed",
	"SteerSmoothing", "CounterSteer", "CSSteerThresh", "CSSpeedThresh",
	"SuspensionFrequency", "RearFrequencyRatio", "SuspensionDamping",
	"SuspensionExtension", "SuspensionCompression", "AntiRoll", "StabilityAssist",
	"CarMass", "MassScale", "FlipTime", "SmokeSlip", "SmokeDensity", "InvertDrive", "InvertSteer",
	"EnterPrompt",
}

local waitedSettings = 0
while not car:GetAttribute("SettingsReady") and waitedSettings < 5 do
	waitedSettings += task.wait(0.1)
end
if not car:GetAttribute("SettingsReady") then
	warn("[CarScript] ما لقيت إعدادات السيارة — تأكد إن CarSettings داخل " .. car.Name .. " وما فيه أخطاء")
	return
end

local Config = car:GetAttributes()

for _, key in ipairs(REQUIRED_SETTINGS) do
	if Config[key] == nil then
		warn("[CarScript] ناقص إعداد '" .. key .. "' في CarSettings — السيارة ما راح تشتغل")
		return
	end
end

local PHYSICS_PARTS = {
	Chassis = true, FrontChassis = true, FrontConnection = true, DriveSeat = true,
	Wheel_FL = true, Wheel_FR = true, Wheel_RL = true, Wheel_RR = true,
	WheelHub_FL = true, WheelHub_FR = true,
}

local WHEEL_SIDE = {
	Wheel_FL = true, Wheel_FR = true, Wheel_RL = true, Wheel_RR = true,
	WheelHub_FL = true, WheelHub_FR = true,
}

local REQUIRED = {
	"Chassis", "Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR",
	"WheelHub_FL", "WheelHub_FR", "LeftMotor", "RightMotor", "LeftServo", "RightServo",
}

for _, name in ipairs(REQUIRED) do
	if not car:FindFirstChild(name, true) then
		warn("[CarScript] ناقص '" .. name .. "' داخل " .. car.Name .. " — السيارة ما راح تشتغل")
		return
	end
end

local function find(name)
	return car:FindFirstChild(name, true)
end

local function asHinge(instance, label, actuator)
	if not instance or not instance:IsA("HingeConstraint") then
		warn("[CarScript] '" .. label .. "' لازم يكون HingeConstraint")
		return nil
	end
	instance.ActuatorType = actuator
	return instance
end

local function totalMass()
	local mass = 0
	for _, part in ipairs(car:GetDescendants()) do
		if part:IsA("BasePart") then
			mass += part:GetMass()
		end
	end
	return mass
end

local function centerOfMass()
	local sum, total = Vector3.zero, 0
	for _, part in ipairs(car:GetDescendants()) do
		if part:IsA("BasePart") then
			local mass = part:GetMass()
			if mass > 0 then
				sum += part.CFrame:PointToWorldSpace(part.CenterOfMass) * mass
				total += mass
			end
		end
	end
	return sum / math.max(total, 1e-6)
end

local function wheelDimensions(wheel)
	local size = wheel.Size
	local dims = { size.X, size.Y, size.Z }
	table.sort(dims)
	return dims[2] / 2, dims[1]
end

local function newAttachment(parent, worldCFrame)
	local attachment = Instance.new("Attachment")
	attachment.Parent = parent
	attachment.WorldCFrame = worldCFrame
	return attachment
end

for _, part in ipairs(car:GetDescendants()) do
	if part:IsA("BasePart") and not PHYSICS_PARTS[part.Name] then
		part.Massless = true
	end
end

local targetMass = Config.CarMass
if targetMass <= 0 and Config.MassScale ~= 1 then
	targetMass = totalMass() * math.max(Config.MassScale, 0.1)
end

if targetMass > 0 then
	local chassis = find("Chassis")
	local mass = totalMass()
	local chassisMass = chassis:GetMass()
	if chassisMass > 0.01 then
		local density = chassis.CurrentPhysicalProperties.Density
		local newDensity = math.clamp(density * (1 + (targetMass - mass) / chassisMass), 0.05, 100)
		chassis.CustomPhysicalProperties = PhysicalProperties.new(newDensity, 0.3, 0.2, 1, 1)
	end
end

local function setGrip(name, friction)
	local wheel = find(name)
	local density = wheel.CurrentPhysicalProperties.Density
	wheel.CustomPhysicalProperties = PhysicalProperties.new(density, math.clamp(friction, 0, 2), 0, 1, 1)
end

setGrip("Wheel_FL", Config.FrontGrip)
setGrip("Wheel_FR", Config.FrontGrip)
setGrip("Wheel_RL", Config.RearGrip)
setGrip("Wheel_RR", Config.RearGrip)

local motors, servos, frontHinges = {}, {}, {}

for _, name in ipairs({ "LeftMotor", "RightMotor" }) do
	local motor = asHinge(find(name), name, Enum.ActuatorType.Motor)
	if motor then
		motor.LimitsEnabled = false
		table.insert(motors, motor)
	end
end

for _, name in ipairs({ "LeftServo", "RightServo" }) do
	local servo = asHinge(find(name), name, Enum.ActuatorType.Servo)
	if servo then
		servo.AngularSpeed = 10
		servo.TargetAngle = 0
		table.insert(servos, servo)
	end
end

for _, name in ipairs({ "WheelHub_FL", "WheelHub_FR" }) do
	local hinge = find(name):FindFirstChildOfClass("HingeConstraint")
	if hinge then
		hinge.ActuatorType = Enum.ActuatorType.None
		hinge.LimitsEnabled = false
		table.insert(frontHinges, hinge)
	else
		warn("[CarScript] ما لقيت HingeConstraint داخل " .. name)
	end
end

local gravity = workspace.Gravity
if Config.GravComp > 0 then
	gravity = math.min(Config.GravComp, workspace.Gravity)
end

local up = seat.CFrame.UpVector
local forward = seat.CFrame.LookVector
local right = seat.CFrame.RightVector
local radius = wheelDimensions(find("Wheel_RR"))

local baseMass = totalMass()
local unsprung = 0
for name in pairs(WHEEL_SIDE) do
	unsprung += find(name):GetMass()
end
local sprung = math.max(baseMass - unsprung, baseMass * 0.5)

local rearAxle = (find("Wheel_RL").Position + find("Wheel_RR").Position) / 2
local frontAxle = (find("Wheel_FL").Position + find("Wheel_FR").Position) / 2
local axleLength = math.max((frontAxle - rearAxle):Dot(forward), 1)
local frontShare = math.clamp((centerOfMass() - rearAxle):Dot(forward) / axleLength, 0.2, 0.8)

local omega = 2 * math.pi * Config.SuspensionFrequency
local corners = {}

local function newForce(attachment, name)
	local force = Instance.new("VectorForce")
	force.Name = name
	force.Attachment0 = attachment
	force.RelativeTo = Enum.ActuatorRelativeTo.World
	force.ApplyAtCenterOfMass = false
	force.Force = Vector3.zero
	force.Parent = car
end

local function buildCorner(hinge)
	local a0, a1 = hinge.Attachment0, hinge.Attachment1
	if not (a0 and a1 and a0.Parent and a1.Parent) then
		return false
	end

	local bodyKey, bodyAttachment, wheelAttachment
	if WHEEL_SIDE[a1.Parent.Name] then
		bodyKey, bodyAttachment, wheelAttachment = "Attachment0", a0, a1
	elseif WHEEL_SIDE[a0.Parent.Name] then
		bodyKey, bodyAttachment, wheelAttachment = "Attachment1", a1, a0
	else
		return false
	end

	local wheelName = (wheelAttachment.Parent.Name:gsub("WheelHub_", "Wheel_"))
	local isFront = wheelName == "Wheel_FL" or wheelName == "Wheel_FR"
	local cornerMass = sprung * (isFront and frontShare or (1 - frontShare)) / 2
	local cornerOmega = omega * (isFront and 1 or Config.RearFrequencyRatio)
	local carrierMass = math.clamp(cornerMass * 0.1, 0.5, 400)
	local unsprungMass = carrierMass + find(wheelName):GetMass()
	if isFront then
		unsprungMass += find("WheelHub_" .. wheelName:sub(-2)):GetMass()
	end

	local holder = bodyAttachment.Parent
	local cf = bodyAttachment.WorldCFrame
	local axisCF = CFrame.fromMatrix(cf.Position, up, forward)

	local carrier = Instance.new("Part")
	carrier.Name = "SuspensionCarrier"
	carrier.Size = Vector3.one * 2
	carrier.Transparency = 1
	carrier.CanCollide = false
	carrier.CanQuery = false
	carrier.CanTouch = false
	carrier.CastShadow = false
	carrier.CFrame = cf
	carrier.CustomPhysicalProperties = PhysicalProperties.new(carrierMass / 8, 0.3, 0, 1, 1)
	carrier.Parent = car

	hinge[bodyKey] = newAttachment(carrier, cf)

	local slide = Instance.new("PrismaticConstraint")
	slide.Name = "Slide_" .. wheelName
	slide.Attachment0 = newAttachment(holder, axisCF)
	slide.Attachment1 = newAttachment(carrier, axisCF)
	slide.LimitsEnabled = true
	slide.LowerLimit = -Config.SuspensionExtension
	slide.UpperLimit = Config.SuspensionCompression
	slide.Parent = car

	local spring = Instance.new("SpringConstraint")
	spring.Name = "Spring_" .. wheelName
	spring.Attachment0 = newAttachment(holder, cf + up * 2)
	spring.Attachment1 = newAttachment(carrier, cf)
	spring.Stiffness = cornerMass * cornerOmega * cornerOmega
	spring.Damping = math.min(2 * Config.SuspensionDamping * cornerMass * cornerOmega, unsprungMass * 75)
	spring.FreeLength = 2 + gravity / (cornerOmega * cornerOmega)
	spring.LimitsEnabled = false
	spring.MaxForce = math.huge
	spring.Parent = car

	newForce(slide.Attachment1, "ARB_C_" .. wheelName)
	newForce(slide.Attachment0, "ARB_H_" .. wheelName)

	corners[wheelName] = {
		wheel = find(wheelName),
		carrier = carrier,
		stiffness = spring.Stiffness,
		isFront = isFront,
	}
	return true
end

for _, hinge in ipairs(motors) do
	if not buildCorner(hinge) then
		warn("[CarScript] ما قدرت أبني التعليق لـ " .. hinge.Name)
	end
end
for _, hinge in ipairs(servos) do
	if not buildCorner(hinge) then
		warn("[CarScript] ما قدرت أبني التعليق لـ " .. hinge.Name)
	end
end

pcall(function() PhysicsService:RegisterCollisionGroup("CarWheels") end)
pcall(function() PhysicsService:RegisterCollisionGroup("CarBodies") end)
pcall(function() PhysicsService:CollisionGroupSetCollidable("CarWheels", "CarBodies", false) end)
pcall(function() PhysicsService:CollisionGroupSetCollidable("CarWheels", "CarWheels", false) end)

local wheelRoots = {}
for name in pairs(WHEEL_SIDE) do
	wheelRoots[find(name).AssemblyRootPart] = true
end
for _, corner in pairs(corners) do
	wheelRoots[corner.carrier.AssemblyRootPart] = true
end
for _, part in ipairs(car:GetDescendants()) do
	if part:IsA("BasePart") then
		part.CollisionGroup = wheelRoots[part.AssemblyRootPart] and "CarWheels" or "CarBodies"
	end
end

local mass = math.max(totalMass(), 1)

for _, servo in ipairs(servos) do
	servo.ServoMaxTorque = math.max(1e6, mass * 5000)
end

local gravityOffset = workspace.Gravity - gravity
if gravityOffset > 0.001 then
	for _, part in ipairs(car:GetDescendants()) do
		if part:IsA("BasePart") and part:GetMass() > 0 then
			local attachment = Instance.new("Attachment")
			attachment.Name = "GravCompAttachment"
			attachment.Parent = part

			local force = Instance.new("VectorForce")
			force.Name = "GravComp"
			force.Attachment0 = attachment
			force.RelativeTo = Enum.ActuatorRelativeTo.World
			force.ApplyAtCenterOfMass = true
			force.Force = Vector3.new(0, part:GetMass() * gravityOffset, 0)
			force.Parent = part
		end
	end
end

local chassisPart = find("Chassis")

local dragForce = Instance.new("VectorForce")
dragForce.Name = "DragForce"
dragForce.Attachment0 = newAttachment(chassisPart, chassisPart.CFrame)
dragForce.RelativeTo = Enum.ActuatorRelativeTo.World
dragForce.ApplyAtCenterOfMass = true
dragForce.Force = Vector3.zero
dragForce.Parent = car

local yawTorque = Instance.new("Torque")
yawTorque.Name = "YawAssistTorque"
yawTorque.Attachment0 = newAttachment(chassisPart, chassisPart.CFrame)
yawTorque.RelativeTo = Enum.ActuatorRelativeTo.World
yawTorque.Torque = Vector3.zero
yawTorque.Parent = car

local flipAlign = Instance.new("AlignOrientation")
flipAlign.Name = "FlipAlign"
flipAlign.Mode = Enum.OrientationAlignmentMode.OneAttachment
flipAlign.Attachment0 = newAttachment(chassisPart, seat.CFrame)
flipAlign.RigidityEnabled = false
flipAlign.MaxTorque = mass * 700
flipAlign.MaxAngularVelocity = 5
flipAlign.Responsiveness = 15
flipAlign.Enabled = false
flipAlign.Parent = car

if seat:IsA("VehicleSeat") then
	seat.HeadsUpDisplay = false
end

local parkTorque = mass * Config.EngineBrake * gravity * radius / 2

local function release()
	for _, hinge in ipairs(frontHinges) do
		hinge.ActuatorType = Enum.ActuatorType.None
	end
	for _, motor in ipairs(motors) do
		motor.AngularVelocity = 0
		motor.MotorMaxTorque = parkTorque
	end
end

local function parkBrake()
	local total = mass * Config.BrakePower * gravity * radius * 0.7
	for _, motor in ipairs(motors) do
		motor.AngularVelocity = 0
		motor.MotorMaxTorque = total * 0.35 / 2
	end
	for _, hinge in ipairs(frontHinges) do
		hinge.ActuatorType = Enum.ActuatorType.Motor
		hinge.AngularVelocity = 0
		hinge.MotorMaxTorque = total * 0.65 / 2
	end
end

parkBrake()

for _, corner in pairs(corners) do
	car:SetAttribute(corner.isFront and "ArbFront" or "ArbRear", Config.AntiRoll * corner.stiffness)
end
car:SetAttribute("Gravity", gravity)
car:SetAttribute("WheelRadius", radius)
car:SetAttribute("Wheelbase", math.abs((find("Wheel_FL").Position - find("Wheel_RL").Position):Dot(forward)))
car:SetAttribute("Track", math.abs((find("Wheel_FL").Position - find("Wheel_FR").Position):Dot(right)))
car:SetAttribute("TotalMass", mass)
car:SetAttribute("Ready", true)

local function setOwner(player)
	for _, part in ipairs(car:GetDescendants()) do
		if part:IsA("BasePart") and not part.Anchored then
			pcall(function()
				if player then
					part:SetNetworkOwner(player)
				else
					part:SetNetworkOwnershipAuto()
				end
			end)
		end
	end
end

local driverParts = {}

local function lightenDriver(character)
	for _, part in ipairs(character:GetDescendants()) do
		if part:IsA("BasePart") and not part.Massless then
			part.Massless = true
			driverParts[part] = true
		end
	end
end

local function restoreDriver()
	for part in pairs(driverParts) do
		if part.Parent then
			part.Massless = false
		end
	end
	table.clear(driverParts)
end

local enterPrompt
if Config.EnterPrompt then
	enterPrompt = Instance.new("ProximityPrompt")
	enterPrompt.Name = "EnterPrompt"
	enterPrompt.ActionText = "ركوب"
	enterPrompt.ObjectText = car.Name
	enterPrompt.HoldDuration = 0
	enterPrompt.MaxActivationDistance = 10
	enterPrompt.RequiresLineOfSight = false
	enterPrompt.Enabled = seat.Occupant == nil
	enterPrompt.Parent = seat

	enterPrompt.Triggered:Connect(function(triggerPlayer)
		local character = triggerPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 and not seat.Occupant then
			local ok = pcall(function()
				seat:Sit(humanoid)
			end)
			if not ok then
				warn("[CarScript] ما قدرت أركب اللاعب بزر الركوب")
			end
		end
	end)
end

seat:GetPropertyChangedSignal("Occupant"):Connect(function()
	local humanoid = seat.Occupant
	local player = humanoid and Players:GetPlayerFromCharacter(humanoid.Parent)
	if enterPrompt then
		enterPrompt.Enabled = humanoid == nil
	end
	setOwner(player)
	restoreDriver()
	if humanoid then
		lightenDriver(humanoid.Parent)
		release()
	else
		parkBrake()
	end
end)

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.FilterDescendantsInstances = { car }

for _, corner in pairs(corners) do
	local wheelRadius, wheelWidth = wheelDimensions(corner.wheel)
	corner.radius = wheelRadius
	local contact = corner.wheel.Position - up * wheelRadius

	local smokeAttachment = Instance.new("Attachment")
	smokeAttachment.Parent = corner.carrier
	smokeAttachment.WorldPosition = contact

	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = "rbxasset://textures/particles/smoke_main.dds"
	emitter.Color = ColorSequence.new(Color3.new(1, 1, 1))
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 2),
		NumberSequenceKeypoint.new(0.5, 6),
		NumberSequenceKeypoint.new(1, 11),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5),
		NumberSequenceKeypoint.new(0.7, 0.8),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Lifetime = NumberRange.new(2.5, 4.5)
	emitter.Speed = NumberRange.new(3, 8)
	emitter.SpreadAngle = Vector2.new(30, 30)
	emitter.Acceleration = Vector3.new(0, 4, 0)
	emitter.Drag = 2
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-40, 40)
	emitter.Rate = 0
	emitter.Parent = smokeAttachment
	corner.emitter = emitter

	local markBase = contact + up * 0.05
	local markCFrame = CFrame.fromMatrix(markBase, right, up)
	local trailLeft = newAttachment(corner.carrier, markCFrame + right * (wheelWidth / 2))
	local trailRight = newAttachment(corner.carrier, markCFrame - right * (wheelWidth / 2))

	local trail = Instance.new("Trail")
	trail.Attachment0 = trailLeft
	trail.Attachment1 = trailRight
	trail.Color = ColorSequence.new(Color3.fromRGB(12, 12, 12))
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.Lifetime = 10
	trail.MinLength = 0.15
	trail.FaceCamera = false
	trail.LightEmission = 0
	trail.Enabled = false
	trail.Parent = corner.carrier
	corner.trail = trail
end

task.spawn(function()
	while car.Parent do
		task.wait(0.05)

		local speed = seat.AssemblyLinearVelocity.Magnitude
		local upNow = seat.CFrame.UpVector
		local ratio = math.clamp(speed / Config.MaxSpeed, 0, 1)

		for _, corner in pairs(corners) do
			local rate = 0
			if speed > 3 then
				local wheel = corner.wheel
				local slip = wheel.AssemblyLinearVelocity - corner.radius * wheel.AssemblyAngularVelocity:Cross(upNow)
				slip -= upNow * slip:Dot(upNow)
				local over = slip.Magnitude - Config.SmokeSlip
				if over > 0 and workspace:Raycast(wheel.Position, -upNow * (corner.radius + 0.7), rayParams) then
					rate = over * 0.9 * (0.3 + 0.7 * ratio) * Config.SmokeDensity
				end
			end
			corner.rate = math.max(rate, (corner.rate or 0) * 0.8)
			corner.emitter.Rate = corner.rate < 0.5 and 0 or corner.rate
			corner.trail.Enabled = rate > 3
		end
	end
end)

task.spawn(function()
	local upsideTime = 0
	while car.Parent do
		task.wait(0.25)
		if seat.CFrame.UpVector.Y > 0.2 then
			upsideTime = 0
		else
			upsideTime += 0.25
			if upsideTime >= Config.FlipTime then
				upsideTime = 0
				local cf = seat.CFrame
				local flat = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
				if flat.Magnitude < 0.1 then
					flat = Vector3.new(cf.UpVector.X, 0, cf.UpVector.Z)
				end
				if flat.Magnitude < 0.1 then
					flat = Vector3.new(0, 0, -1)
				end
				flipAlign.CFrame = CFrame.lookAt(Vector3.zero, flat.Unit)
				flipAlign.Enabled = true
				task.wait(1.5)
				flipAlign.Enabled = false
			end
		end
	end
end)
