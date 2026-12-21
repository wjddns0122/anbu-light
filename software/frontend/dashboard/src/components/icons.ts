// Figma 디자인에서 내려받은 아이콘(lucide 계열). 파일은 고치지 않고 그대로 쓴다.
// 새 아이콘은 src/assets/icons/에 넣고 여기에 등록한다.
import activity from '../assets/icons/activity.svg'
import bell from '../assets/icons/bell.svg'
import box from '../assets/icons/box.svg'
import chartColumn from '../assets/icons/chart-column.svg'
import check from '../assets/icons/check.svg'
import chevronRight from '../assets/icons/chevron-right.svg'
import circleCheck from '../assets/icons/circle-check.svg'
import clock from '../assets/icons/clock.svg'
import dot from '../assets/icons/dot.svg'
import droplets from '../assets/icons/droplets.svg'
import hourglass from '../assets/icons/hourglass.svg'
import house from '../assets/icons/house.svg'
import info from '../assets/icons/info.svg'
import logOut from '../assets/icons/log-out.svg'
import mail from '../assets/icons/mail.svg'
import moon from '../assets/icons/moon.svg'
import phone from '../assets/icons/phone.svg'
import refreshCw from '../assets/icons/refresh-cw.svg'
import search from '../assets/icons/search.svg'
import send from '../assets/icons/send.svg'
import shieldCheck from '../assets/icons/shield-check.svg'
import siren from '../assets/icons/siren.svg'
import squarePen from '../assets/icons/square-pen.svg'
import thermometer from '../assets/icons/thermometer.svg'
import triangleAlert from '../assets/icons/triangle-alert.svg'
import userRound from '../assets/icons/user-round.svg'
import users from '../assets/icons/users.svg'
import wifi from '../assets/icons/wifi.svg'
import wifiOff from '../assets/icons/wifi-off.svg'
import x from '../assets/icons/x.svg'

export const icons = {
  activity,
  bell,
  box,
  'chart-column': chartColumn,
  check,
  'chevron-right': chevronRight,
  'circle-check': circleCheck,
  clock,
  dot,
  droplets,
  hourglass,
  house,
  info,
  'log-out': logOut,
  mail,
  moon,
  phone,
  'refresh-cw': refreshCw,
  search,
  send,
  'shield-check': shieldCheck,
  siren,
  'square-pen': squarePen,
  thermometer,
  'triangle-alert': triangleAlert,
  'user-round': userRound,
  users,
  wifi,
  'wifi-off': wifiOff,
  x,
} as const

export type IconName = keyof typeof icons
