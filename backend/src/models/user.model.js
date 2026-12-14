import mongoose from "mongoose";

const userSchema = new mongoose.Schema(
  {
    email: {
      type: String,
      required: true,
      unique: true,
      lowercase: true,
      trim: true,
    },
    fullName: {
      type: String,
      required: true,
      trim: true,
    },
    password: {
      type: String,
      required: true,
      minlength: 8,
    },
    role: {
      type: String,
      enum: ["patient", "doctor"],
      default: "patient",
      required: true,
    },
    specialty: {
      type: String, // doctors only, e.g. "Cardiology"
      default: "",
      trim: true,
    },
    profilePic: {
      type: String, // S3 object key (or a public URL)
      default: "",
    },
  },
  { timestamps: true }
);

const User = mongoose.model("User", userSchema);

export default User;
