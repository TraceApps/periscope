// What every page may show about the server: its name, once an admin has
// given it one (Settings), from the setup check the app starts with.
// userId: who is signed in here, for what this browser keeps per person.
export const server = $state({ name: null, strongPasswords: false, userId: null });

// A page further in that shows its own way back (a Server section on a
// phone, back to Server): the shell's link to You steps aside for it.
export const ownBack = $state({ on: false });
