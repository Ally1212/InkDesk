import { languages } from '@codemirror/language-data'
import { oneDark } from '@codemirror/theme-one-dark'
import { CrepeBuilder } from '@milkdown/crepe/builder'
import { blockEdit } from '@milkdown/crepe/feature/block-edit'
import { codeMirror } from '@milkdown/crepe/feature/code-mirror'
import { cursor } from '@milkdown/crepe/feature/cursor'
import { imageBlock } from '@milkdown/crepe/feature/image-block'
import { latex } from '@milkdown/crepe/feature/latex'
import { linkTooltip } from '@milkdown/crepe/feature/link-tooltip'
import { listItem } from '@milkdown/crepe/feature/list-item'
import { placeholder } from '@milkdown/crepe/feature/placeholder'
import { table } from '@milkdown/crepe/feature/table'
import { toolbar } from '@milkdown/crepe/feature/toolbar'
import { editorViewCtx } from '@milkdown/kit/core'
import { listenerConfigCtx } from '@milkdown/kit/plugin/listener'
import { TextSelection } from '@milkdown/kit/prose/state'
import '@milkdown/crepe/theme/common/prosemirror.css'
import '@milkdown/crepe/theme/common/reset.css'
import '@milkdown/crepe/theme/common/block-edit.css'
import '@milkdown/crepe/theme/common/code-mirror.css'
import '@milkdown/crepe/theme/common/cursor.css'
import '@milkdown/crepe/theme/common/image-block.css'
import '@milkdown/crepe/theme/common/link-tooltip.css'
import '@milkdown/crepe/theme/common/list-item.css'
import '@milkdown/crepe/theme/common/placeholder.css'
import '@milkdown/crepe/theme/common/toolbar.css'
import '@milkdown/crepe/theme/common/table.css'
import '@milkdown/crepe/theme/common/latex.css'
import '@milkdown/crepe/theme/classic.css'
import './editor.css'

const messageHandler = window.webkit?.messageHandlers?.wenyeEditor

function post(message) {
  try {
    messageHandler?.postMessage(message)
  } catch {
    // The host can be gone while the page is unloading.
  }
}

function splitDocument(source) {
  const bom = source.startsWith('\uFEFF') ? '\uFEFF' : ''
  let text = bom ? source.slice(1) : source
  const eol = text.match(/\r\n?|\n/)?.[0] ?? '\n'
  text = text.replace(/\r\n?/g, '\n')

  let frontmatter = ''
  const match = text.match(/^---[ \t]*\n(?:[\s\S]*?\n)?(?:---|\.\.\.)[ \t]*(?:\n|$)/)
  if (match) {
    const inner = match[0]
      .replace(/^---[ \t]*\n/, '')
      .replace(/(?:---|\.\.\.)[ \t]*\n?$/, '')
    if (/(?:^|\n)[A-Za-z_][A-Za-z0-9_-]*[ \t]*:/.test(inner)) {
      frontmatter = match[0]
    }
  }

  return { bom, eol, frontmatter, body: text.slice(frontmatter.length) }
}

function restoreDocument(format, body) {
  return format.bom + (format.frontmatter + body).replace(/\n/g, format.eol)
}

function imageAsDataURL(file) {
  return new Promise((resolve, reject) => {
    if (!file.type.startsWith('image/')) {
      reject(new Error('请选择图片文件。'))
      return
    }
    const reader = new FileReader()
    reader.onload = () => resolve(String(reader.result))
    reader.onerror = () => reject(reader.error ?? new Error('无法读取图片。'))
    reader.readAsDataURL(file)
  })
}

function reportError(error) {
  const message = error instanceof Error ? error.message : String(error)
  post({ type: 'error', message })
}

const bootstrap = window.__WENYE_BOOTSTRAP__ ?? { markdown: '', editable: true }
let format = splitDocument(typeof bootstrap.markdown === 'string' ? bootstrap.markdown : '')
let lastEmittedMarkdown = typeof bootstrap.markdown === 'string' ? bootstrap.markdown : ''
let lastSelectionText = ''
let editorReady = false
let revision = 0
let pendingReadonly = bootstrap.editable === false
let crepe = null

const featureConfigs = {
  blockEdit: {
    textGroup: {
      label: '文本',
      text: { label: '正文' },
      h1: { label: '一级标题' },
      h2: { label: '二级标题' },
      h3: { label: '三级标题' },
      h4: { label: '四级标题' },
      h5: { label: '五级标题' },
      h6: { label: '六级标题' },
      quote: { label: '引用' },
      divider: { label: '分割线' },
    },
    listGroup: {
      label: '列表',
      bulletList: { label: '无序列表' },
      orderedList: { label: '有序列表' },
      taskList: { label: '任务列表' },
    },
    advancedGroup: {
      label: '插入',
      image: { label: '图片' },
      codeBlock: { label: '代码块' },
      table: { label: '表格' },
      math: { label: '公式' },
    },
  },
  codeMirror: {
    languages: [...languages],
    theme: oneDark,
    searchPlaceholder: '搜索语言',
    noResultText: '没有匹配的语言',
    copyText: '复制',
    previewLabel: '预览',
    previewToggleText: (previewOnly) => (previewOnly ? '编辑代码' : '预览'),
  },
  linkTooltip: {
    inputPlaceholder: '粘贴链接…',
    onCopyLink: (link) => post({ type: 'copy', text: link }),
  },
  imageBlock: {
    inlineUploadButton: '上传图片',
    inlineUploadPlaceholderText: '或粘贴图片链接',
    blockUploadButton: '上传图片',
    blockConfirmButton: '确认',
    blockCaptionPlaceholderText: '填写图片说明',
    blockUploadPlaceholderText: '或粘贴图片链接',
    onUpload: imageAsDataURL,
  },
  placeholder: {
    text: '开始写作…',
    mode: 'doc',
  },
  toolbar: {
    boldLabel: '加粗',
    italicLabel: '斜体',
    strikethroughLabel: '删除线',
    codeLabel: '行内代码',
    linkLabel: '链接',
    latexLabel: '行内公式',
  },
}

function selectionText(state) {
  const { selection, doc } = state
  if (selection.empty) return ''
  return doc.textBetween(selection.from, selection.to, '\n\n', '\n')
}

function publishSelection(text) {
  if (text === lastSelectionText) return
  lastSelectionText = text
  post({ type: 'selection', text, revision })
}

function publishMarkdown(next) {
  const output = restoreDocument(format, next)
  if (output === lastEmittedMarkdown) return
  lastEmittedMarkdown = output
  post({ type: 'markdown', markdown: output, revision })
}

window.wenye = {
  setMarkdown(markdown, nextRevision) {
    if (!crepe || typeof markdown !== 'string') return
    try {
      format = splitDocument(markdown)
      lastEmittedMarkdown = markdown
      revision = nextRevision
      lastSelectionText = null
      crepe.setMarkdown(format.body, { addToHistory: false, origin: 'wenye' })
      if (editorReady) {
        crepe.editor.action((ctx) => {
          const view = ctx.get(editorViewCtx)
          const { selection, tr } = view.state
          if (!selection.empty) {
            const cursor = TextSelection.between(selection.$from, selection.$from)
            view.dispatch(tr.setSelection(cursor))
          }
          publishSelection(selectionText(view.state))
        })
      }
    } catch (error) {
      reportError(error)
    }
  },
  setReadonly(value) {
    pendingReadonly = Boolean(value)
    if (crepe && editorReady) crepe.setReadonly(pendingReadonly)
  },
}

async function startEditor() {
  try {
    crepe = new CrepeBuilder({
      root: document.getElementById('editor'),
      defaultValue: format.body,
      preserveSource: true,
    })
    // Keep Crepe's active feature order and CodeMirror defaults.
    cursor(crepe.editor)
    listItem(crepe.editor)
    linkTooltip(crepe.editor, featureConfigs.linkTooltip)
    imageBlock(crepe.editor, featureConfigs.imageBlock)
    blockEdit(crepe.editor, featureConfigs.blockEdit)
    placeholder(crepe.editor, featureConfigs.placeholder)
    toolbar(crepe.editor, featureConfigs.toolbar)
    codeMirror(crepe.editor, featureConfigs.codeMirror)
    table(crepe.editor)
    latex(crepe.editor)

    crepe.editor.config((ctx) => ctx.set(listenerConfigCtx, { debounce: 0 }))
    crepe.on((listener) => {
      listener.markdownUpdated((_ctx, markdown) => {
        if (editorReady) publishMarkdown(markdown)
      })
      listener.stateUpdated((_ctx, state) => {
        if (editorReady) publishSelection(selectionText(state))
      })
    })

    await crepe.create()
    crepe.editor.action((ctx) => {
      ctx.get(editorViewCtx).dom.setAttribute('aria-label', '文档正文')
    })
    editorReady = true
    crepe.setReadonly(pendingReadonly)
    post({ type: 'ready' })
  } catch (error) {
    reportError(error)
    const root = document.getElementById('editor')
    if (root) {
      root.innerHTML = ''
      const message = document.createElement('div')
      message.className = 'wenye-error'
      message.textContent = '无法加载编辑器。请重新打开应用。'
      root.appendChild(message)
    }
  }
}

startEditor()

window.addEventListener('error', (event) => {
  if (!editorReady) reportError(event.error ?? event.message)
})

window.addEventListener('unhandledrejection', (event) => {
  reportError(event.reason)
})
