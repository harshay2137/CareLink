// Who may see and message whom.
// Patients can only contact doctors; doctors can contact patients and other doctors.
export const ROLES = ["patient", "doctor"];

export const canCommunicate = (me, other) => {
  if (!me || !other) return false;
  if (String(me._id) === String(other._id)) return false;
  if (me.role === "patient") return other.role === "doctor";
  return true;
};

export const contactFilter = (me) =>
  me.role === "patient"
    ? { _id: { $ne: me._id }, role: "doctor" }
    : { _id: { $ne: me._id } };
