import crypto from "crypto";
import bcrypt from "bcryptjs";
import { generateToken, cookieOptions } from "../lib/utils.js";
import { audit } from "../lib/audit.js";
import { uploadImage, presentUser } from "../lib/storage.js";
import { ROLES } from "../lib/careTeam.js";
import User from "../models/user.model.js";

// Constant-time comparison, so the invite code can't be guessed by timing responses
const safeEqual = (a, b) => {
  const x = Buffer.from(String(a || ""));
  const y = Buffer.from(String(b || ""));
  return x.length === y.length && crypto.timingSafeEqual(x, y);
};

export const signup = async (req, res) => {
  const { fullName, email, password, role = "patient", specialty = "", inviteCode } = req.body;
  try {
    if (!fullName || !email || !password) {
      return res.status(400).json({ message: "All fields are required" });
    }

    if (password.length < 8) {
      return res.status(400).json({ message: "Password must be at least 8 characters" });
    }

    if (!ROLES.includes(role)) {
      return res.status(400).json({ message: "Invalid role" });
    }

    // Only verified clinicians can register as doctors: they need the invite code
    // that the clinic admin reads from AWS Secrets Manager.
    if (role === "doctor" && !safeEqual(inviteCode, process.env.DOCTOR_INVITE_CODE)) {
      audit(req, "auth.signup", { outcome: "denied", reason: "invalid_doctor_invite_code" });
      return res.status(403).json({ message: "A valid clinic invite code is required to register as a doctor" });
    }

    const user = await User.findOne({ email: email.toLowerCase().trim() });

    if (user) return res.status(400).json({ message: "Email already exists" });

    const salt = await bcrypt.genSalt(12);
    const hashedPassword = await bcrypt.hash(password, salt);

    const newUser = new User({
      fullName,
      email,
      password: hashedPassword,
      role,
      specialty: role === "doctor" ? specialty : "",
    });

    await newUser.save();
    generateToken(newUser._id, res);
    audit(req, "auth.signup", { actorId: newUser._id, actorRole: newUser.role });

    res.status(201).json(await presentUser(newUser));
  } catch (error) {
    console.log("Error in signup controller", error.message);
    res.status(500).json({ message: "Internal Server Error" });
  }
};

export const login = async (req, res) => {
  const { email, password } = req.body;
  try {
    const user = await User.findOne({ email: String(email || "").toLowerCase().trim() });

    if (!user || !(await bcrypt.compare(String(password || ""), user.password))) {
      // the email address is not logged: it is personal data
      audit(req, "auth.login", { outcome: "denied", reason: "invalid_credentials" });
      return res.status(400).json({ message: "Invalid credentials" });
    }

    generateToken(user._id, res);
    audit(req, "auth.login", { actorId: user._id, actorRole: user.role });

    res.status(200).json(await presentUser(user));
  } catch (error) {
    console.log("Error in login controller", error.message);
    res.status(500).json({ message: "Internal Server Error" });
  }
};

export const logout = (req, res) => {
  try {
    res.cookie("jwt", "", { ...cookieOptions(), maxAge: 0 });
    audit(req, "auth.logout");
    res.status(200).json({ message: "Logged out successfully" });
  } catch (error) {
    console.log("Error in logout controller", error.message);
    res.status(500).json({ message: "Internal Server Error" });
  }
};

export const updateProfile = async (req, res) => {
  try {
    const { profilePic } = req.body;
    const userId = req.user._id;

    if (!profilePic) {
      return res.status(400).json({ message: "Profile pic is required" });
    }

    const key = await uploadImage(profilePic, `profile-pics/${userId}`);
    const updatedUser = await User.findByIdAndUpdate(userId, { profilePic: key }, { returnDocument: "after" });
    audit(req, "profile.update", { targetId: userId });

    res.status(200).json(await presentUser(updatedUser));
  } catch (error) {
    console.log("error in update profile:", error.message);
    res.status(error.status || 500).json({ message: error.status ? error.message : "Internal server error" });
  }
};

export const checkAuth = async (req, res) => {
  try {
    res.status(200).json(await presentUser(req.user));
  } catch (error) {
    console.log("Error in checkAuth controller", error.message);
    res.status(500).json({ message: "Internal Server Error" });
  }
};
