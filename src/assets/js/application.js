import "@hotwired/turbo"
import { Application } from "@hotwired/stimulus"
import { eagerLoadControllersFrom } from "stimulus-loading"

const application = Application.start()
eagerLoadControllersFrom("controllers", application)
