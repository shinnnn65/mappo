import iconData from './generated/vscode-file-icons.json'

interface IconMap {
  fileNames: Record<string, string>
  extensions: Record<string, string>
  extensions2: Record<string, string>
  folders: Record<string, [string, string]>
  file: string
  folder: string
  folderExpanded: string
  light: Record<string, string>
}

export interface FileIconOptions {
  directory?: boolean
  expanded?: boolean
  light?: boolean
}

const icons = iconData as unknown as IconMap

function baseName(name: string) {
  const clean = name.replace(/[\\/]+$/, '')
  return (clean.split(/[\\/]/).pop() || clean).toLowerCase()
}

export function resolveFileIcon(name: string, options: FileIconOptions = {}) {
  const base = baseName(name)
  let icon = ''
  if (options.directory) {
    const pair = icons.folders[base]
    icon = pair ? pair[options.expanded ? 1 : 0] : options.expanded ? icons.folderExpanded : icons.folder
  } else {
    icon = icons.fileNames[base] || ''
    if (!icon) {
      const parts = base.split('.')
      if (parts.length > 1) {
        const compound = parts.slice(-2).join('.')
        icon = icons.extensions2[compound] || ''
        if (!icon) {
          const extension = parts[parts.length - 1]
          icon = extension ? icons.extensions[extension] || '' : ''
        }
      } else {
        icon = icons.extensions[base] || ''
      }
    }
    icon ||= icons.file
  }
  return options.light ? icons.light[icon] || icon : icon
}
