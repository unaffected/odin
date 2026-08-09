package messages

// The built-in rule-default templates: the last layer of render's
// resolution order, registered into the package-global `defaults` map
// (declared in messages.odin). This file is the registration surface
// validator rules seed as they ship — Task 10 onward adds one entry per
// rule here as each rule lands. It starts empty: a finding for a rule with
// no entry here (and no field/application/catalog override either) renders
// through render's hardcoded fallback, "The {field} is invalid ({rule})."
//
// `defaults` (messages.odin) auto-allocates on first assignment — Odin
// grows a nil map in place — so there is nothing to initialize here yet.
// Task 10+ adds direct assignments, e.g.:
//
//   defaults["min_length"] = {
//       message = "The {field} must be at least {min} characters.",
//       negated = "The {field} must be shorter than {min} characters.",
//   }
