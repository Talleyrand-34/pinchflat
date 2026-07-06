window.copyTextToClipboard = async (text) => {
  // Navigator clipboard api needs a secure context (https)
  if (navigator.clipboard && window.isSecureContext) {
    await navigator.clipboard.writeText(text)
  } else {
    const textArea = document.createElement('textarea')
    textArea.value = text
    // Move textarea out of the viewport so it's not visible
    textArea.style.position = 'absolute'
    textArea.style.left = '-999999px'

    document.body.prepend(textArea)
    textArea.select()

    try {
      document.execCommand('copy')
    } catch (error) {
      console.error(error)
    } finally {
      textArea.remove()
    }
  }
}

window.copyWithCallbacks = async (text, onCopy, onAfterDelay, delay = 4000) => {
  await window.copyTextToClipboard(text)
  onCopy()
  setTimeout(onAfterDelay, delay)
}

window.markVersionAsSeen = (versionString) => {
  localStorage.setItem('seenVersion', versionString)
}

window.isVersionSeen = (versionString) => {
  return localStorage.getItem('seenVersion') === versionString
}

// Backs the source "Storage location" folder picker. Browses sub-directories under the downloads
// base via the /sources/directories JSON endpoint, letting the user click into a folder while a
// bound text input still allows typing a path directly.
window.storageDirPicker = (initialValue) => ({
  open: false,
  value: initialValue || '',
  browsePath: '',
  dirs: [],
  breadcrumbs: [],
  loading: false,
  error: null,

  toggle() {
    this.open = !this.open
    if (this.open) this.load(this.value || '')
  },

  async load(path) {
    this.loading = true
    this.error = null
    try {
      // No explicit Accept header: the browser pipeline only accepts "html", and the controller
      // renders JSON regardless. Sending Accept: application/json would 406.
      const res = await fetch('/sources/directories?path=' + encodeURIComponent(path || ''))
      const data = await res.json()
      this.browsePath = data.path
      this.dirs = data.dirs
      this.breadcrumbs = data.breadcrumbs
    } catch (e) {
      this.error = 'Could not load folders'
    } finally {
      this.loading = false
    }
  },

  choose() {
    this.value = this.browsePath
    this.open = false
  }
})

window.dispatchFor = (elementOrId, eventName, detail = {}) => {
  const element =
    typeof elementOrId === 'string' ? document.getElementById(elementOrId) : elementOrId

  // This is needed to ensure the DOM has updated before dispatching the event.
  // Doing so ensures that the latest DOM state is what's sent to the server
  setTimeout(() => {
    element.dispatchEvent(new Event(eventName, { bubbles: true, detail }))
  }, 0)
}
