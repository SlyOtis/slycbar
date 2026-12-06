export const dirname = (p) => String(p).replace(/\/[^/]*$/, "")
export const isAbsolute = (p) => String(p).startsWith("/")
export const relative = (a, b) => b
export const env = {}
export const fileURLToPath = (u) => String(u).replace(/^file:\/\//, "")
export const pathToFileURL = (p) => new URL("file://" + p)
