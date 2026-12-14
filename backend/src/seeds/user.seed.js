// Demo data for LOCAL DEVELOPMENT ONLY. Never seed fake users into a real environment.
// Usage: node src/seeds/user.seed.js   (all demo users get the password Demo@12345)
import { config } from "dotenv";
import bcrypt from "bcryptjs";
import { connectDB } from "../lib/db.js";
import User from "../models/user.model.js";

config();

const seedUsers = [
  { email: "dr.anita.rao@example.com", fullName: "Dr. Anita Rao", role: "doctor", specialty: "General Medicine" },
  { email: "dr.vikram.shah@example.com", fullName: "Dr. Vikram Shah", role: "doctor", specialty: "Cardiology" },
  { email: "dr.meera.iyer@example.com", fullName: "Dr. Meera Iyer", role: "doctor", specialty: "Dermatology" },
  { email: "rahul.patient@example.com", fullName: "Rahul Verma", role: "patient" },
  { email: "priya.patient@example.com", fullName: "Priya Nair", role: "patient" },
  { email: "arjun.patient@example.com", fullName: "Arjun Mehta", role: "patient" },
];

const seedDatabase = async () => {
  try {
    await connectDB();
    const password = await bcrypt.hash("Demo@12345", 12);
    await User.insertMany(seedUsers.map((u) => ({ ...u, password })));
    console.log("Database seeded successfully");
  } catch (error) {
    console.error("Error seeding database:", error);
  } finally {
    process.exit(0);
  }
};

seedDatabase();
