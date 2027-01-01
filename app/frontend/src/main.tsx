import { StrictMode } from "react"
import { createRoot } from "react-dom/client"
import { App } from "./App"
import { isNative } from "./lib/api"
import "./index.css"

document.documentElement.toggleAttribute("data-native", isNative)

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
