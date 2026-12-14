// Read the CSS in its actual import order. Normalize only presentation whitespace
// so rules can be tested independently of line wrapping and indentation.
import { readFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import postcss from 'postcss'

const root = fileURLToPath(new URL('../src/style.css', import.meta.url))

function readStylesheet(path) {
  const source = postcss.parse(readFileSync(path, 'utf8'), { from: path })
  return source.nodes
    .map((node) => {
      if (node.type === 'atrule' && node.name === 'import') {
        const relative = node.params.match(/^["']([^"']+)["']$/)?.[1]
        if (!relative) throw new Error('Unsupported CSS import: ' + node.params)
        return readStylesheet(resolve(dirname(path), relative))
      }
      return compact(node)
    })
    .join('\n')
}

const whitespace = (value) =>
  value
    .replace(/\s+/g, ' ')
    .replace(/\s*,\s*/g, ',')
    .replace(/\s*\/\s*/g, '/')

function compact(node) {
  if (node.type === 'comment') return '/* ' + node.text + ' */'
  if (node.type === 'decl') {
    return node.prop + ':' + whitespace(node.value) + (node.important ? '!important' : '')
  }
  const head =
    node.type === 'rule'
      ? whitespace(node.selector)
          .replace(/\s*>\s*/g, '>')
          .replace(/\(\s+/g, '(')
          .replace(/\s+\)/g, ')')
      : '@' + node.name + ' ' + whitespace(node.params)
  return node.nodes ? head + '{' + node.nodes.map(compact).join(';') + '}' : head + ';'
}

export const css = readStylesheet(root)
