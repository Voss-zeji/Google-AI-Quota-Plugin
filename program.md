# Google AI 查询插件

## 地址

- 本地代码位于当前仓库，桌面入口为 `src/gee-quota.ps1`。
- 公开仓库为 [Google-AI-Quota-Plugin](https://github.com/Voss-zeji/Google-AI-Quota-Plugin)。

## 目标

在 Windows 托盘中查询 Google Earth Engine 和 Colab 额度，以易读的无衬线字体显示用量、提醒和会员权益。用本机数据库保存查询记录，支持导入旧记录。发布的代码和历史中不包含实际账户、云项目、凭据或个人记录。

## 验收

测试独立查询、托盘行为、定时刷新、数据库读写和重复导入。核实公开版本在没有个人配置时可以运行离线测试。
