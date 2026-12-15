const auth = require('../../utils/auth')
const { openApp } = require('../../utils/openApp')
const { DOWNLOAD_URL, API_BASE } = require('../../utils/config')

Page({
  data: {
    loggedIn: false,
    user: {},
  },

  onShow() {
    const user = auth.getUser() || {}
    this.setData({
      loggedIn: !!auth.getToken(),
      user,
      forest: null,
    })
    const token = auth.getToken()
    if (token) {
      auth.fetchMe().then((u) => {
        if (auth.getToken() === token) this.setData({ user: u || {} })
      }).catch(() => {})
      wx.request({
        url: `${API_BASE}/api/forest-backup/summary`,
        header: { Authorization: `Bearer ${token}` },
        success: ({ statusCode, data }) => {
          if (auth.getToken() === token && statusCode === 200) {
            this.setData({ forest: data.state })
          }
        },
      })
    }
  },

  goLogin() {
    wx.navigateTo({ url: '/pages/login/index' })
  },

  logout() {
    auth.clearSession()
    this.setData({ loggedIn: false, user: {}, forest: null })
    wx.showToast({ title: '已退出', icon: 'none' })
  },

  openApp() {
    openApp('home')
  },

  copyDownload() {
    wx.setClipboardData({ data: DOWNLOAD_URL })
  },
})
