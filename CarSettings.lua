-- CarSettings (Script) — داخل موديل السيارة، جنب CarScript
--
-- هذا الملف هو المكان الوحيد لإعدادات السيارة.
-- يكتب الإعدادات كـ Attributes على الموديل، وبعدها يكتب SettingsReady = true.
-- CarScript يستنى SettingsReady ثم ياخذ نسخة من الإعدادات.
-- CarControl يقرأ الإعدادات من نفس الـ Attributes.
-- بدون require وبدون ModuleScript.
--
-- طريقة التعديل:
--   1) اختر نوع السيارة في CAR_TYPE.
--   2) لو تبي تغير شي لهذي السيارة فقط، حطه في Overrides (يغلب النوع).
--   3) لا تغير الأرقام في Base إلا لو تبي تغير كل الأنواع.
--
-- لو أضفت إعداد جديد:
--   - حطه في Base (مع قيمة افتراضية).
--   - حطه في REQUIRED_SETTINGS أول CarScript.
--   - وثّقه في README (قسم 6).
-- (الأرقام الحالية تحتاج ضبط بعد التجربة داخل Studio)

local car = script.Parent

-- نوع السيارة: Normal | Sport | Armored | Heavy
local CAR_TYPE = "Normal"

-- الإعدادات الأساسية (النوع Normal)
local Base = {
	-- السرعة والتسارع
	MaxSpeed = 110,
	ReverseSpeed = 30,
	Acceleration = 15,
	EngineBrake = 0.1,
	DragDecel = 3,
	RollingResistance = 0.4,
	InvertDrive = false,

	-- الفرامل
	BrakePower = 1.4,

	-- الجاذبية والوزن
	GravComp = 35,
	CarMass = 0, -- وزن مطلق (0 = ما يستخدم)
	MassScale = 1, -- مضاعف لوزن الموديل الحالي (يشتغل بس لما CarMass = 0)

	-- الإطارات
	FrontGrip = 1.5,
	RearGrip = 1.6,
	SlideGrip = 0.8,

	-- التوجيه
	SteerOuter = 36,
	SteerInner = 39,
	SteerDecay = 260,
	MinSteer = 25,
	SteerSpeed = 3,
	ReturnSpeed = 5,
	SteerSmoothing = 3,
	CounterSteer = 100,
	CSSteerThresh = 10,
	CSSpeedThresh = 10,
	InvertSteer = false,

	-- التعليق
	SuspensionFrequency = 1.8,
	RearFrequencyRatio = 1.1,
	SuspensionDamping = 0.5,
	SuspensionExtension = 0.5,
	SuspensionCompression = 0.4,
	AntiRoll = 0.4,

	-- المساعدات والانقلاب
	StabilityAssist = 0.4,
	FlipTime = 3,

	-- التأثيرات
	SmokeSlip = 4,
	SmokeDensity = 1,

	-- أشياء ثانية
	EnterPrompt = true, -- زر الركوب (ProximityPrompt) على المقعد
}

-- تعديلات كل نوع: بس القيم اللي تختلف عن Base
-- (اتجاهات للتجربة، مو أرقام نهائية)
local Presets = {
	Normal = {},

	Sport = {
		MaxSpeed = 140,
		Acceleration = 22,
		FrontGrip = 1.8,
		RearGrip = 1.9,
		SuspensionFrequency = 2.4,
		SuspensionExtension = 0.4,
		SuspensionCompression = 0.3,
		AntiRoll = 0.5,
		SteerSpeed = 4,
	},

	Armored = {
		MassScale = 1.6,
		MaxSpeed = 90,
		Acceleration = 11,
		AntiRoll = 0.7,
	},

	Heavy = {
		MassScale = 2.5,
		MaxSpeed = 80,
		Acceleration = 7,
		BrakePower = 1.0,
		SteerOuter = 30,
		SteerInner = 33,
	},
}

-- تعديلات خاصة بهذي السيارة فقط (تغلب النوع). مثال: Overrides = { MaxSpeed = 120 }
local Overrides = {}

-- ما تحتاج تعدل تحت هذا الخط --------------------------------------------

local Settings = {}
for key, value in pairs(Base) do
	Settings[key] = value
end

local preset = Presets[CAR_TYPE]
if not preset then
	warn("[CarSettings] نوع السيارة '" .. tostring(CAR_TYPE) .. "' غير موجود، راح أستخدم Normal")
	CAR_TYPE = "Normal"
	preset = Presets.Normal
end

local function apply(source, label)
	for key, value in pairs(source) do
		if Base[key] == nil then
			warn("[CarSettings] الإعداد '" .. key .. "' في " .. label .. " غير موجود في Base — تجاهلته")
		elseif type(value) ~= type(Base[key]) then
			warn("[CarSettings] نوع القيمة غلط للإعداد '" .. key .. "' في " .. label .. " — تجاهلته")
		else
			Settings[key] = value
		end
	end
end

apply(preset, "Presets." .. CAR_TYPE)
apply(Overrides, "Overrides")

for key, value in pairs(Settings) do
	car:SetAttribute(key, value)
end
car:SetAttribute("CarType", CAR_TYPE)

car:SetAttribute("SettingsReady", true)
