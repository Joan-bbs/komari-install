import { useState,useEffect } from "react"
import "./joan.css"
type Row={id:string;name:string;group:string;version:string;desired:string;actual:{Build:string;Day:number;Interval:number;SSHOff:boolean;UpdatesOff:boolean;Include:string;Exclude:string;Mounts:string;Revision:string;Problem:string;Up:number;Down:number;Seen:number}}
type Result={rows:Row[];now:number;size:number;code:string}
const gib=2**30
const traffic=(n:number)=>(n/gib).toFixed(3)
async function request(Action:string,IDs:string[],fields:Record<string,unknown>={}):Promise<Result>{
 const res=await fetch("/api/admin/joan",{method:"POST",headers:{"Content-Type":"application/json","X-Komari-UI":"1"},body:JSON.stringify({Action,IDs,...fields})})
 const obj=await res.json()
 if(!res.ok)throw Error(obj.error||"操作失败，请重新登录并重试")
 return obj
}
export function useRemembered<T>(name:string,initial:T){
 const key="joan.r7."+name
 const [value,setValue]=useState<T>(()=>{
  try{
   const saved=JSON.parse(localStorage.getItem(key)||"null")
   if(saved===null||typeof initial!==typeof saved)return initial
   if(typeof initial==="object"&&initial!==null){
    const safe={...initial} as Record<string,unknown>
    for(const k of Object.keys(safe))if(!["disableWebSsh","disableAutoUpdate","ignoreUnsafeCert"].includes(k)&&typeof safe[k]===typeof saved[k])safe[k]=saved[k]
    return safe as T
   }
   return saved as T
  }catch{return initial}
 })
 useEffect(()=>{try{localStorage.setItem(key,JSON.stringify(value))}catch{/* storage disabled */}},[key,value])
 return [value,setValue] as const
}
export function JoanConsole(){
 const [opened,open]=useState(false)
 const [state,show]=useState<Result>()
 const [ids,select]=useState<string[]>([])
 const [msg,notice]=useState("")
 const [busy,wait]=useState(false)
 const [cmd,command]=useState("")
 const [query,search]=useState("")
 const [tab,switchTab]=useState("配置")
 const refresh=()=>request("list",[]).then(show).catch(e=>notice(String(e)))
 useEffect(()=>{if(!opened)return;void refresh();const t=setInterval(refresh,15000);return()=>clearInterval(t)},[opened])
 useEffect(()=>{if(cmd){const t=setTimeout(()=>command(""),300000);return()=>clearTimeout(t)}},[cmd])
 async function run(action:string,fields:Record<string,unknown>={}){
   wait(true);notice("");command("")
   try{
    const r=await request(action,ids,fields)
    if(action==="ticket"){
     const url=location.origin
     command("curl -fsSL https://github.com/Joan-bbs/komari-install/releases/latest/download/install.sh -o /root/k.sh && bash /root/k.sh agent -e "+url+" --ticket "+r.code)
     notice("仅可使用一次，5 分钟后失效。请在目标 Linux 服务器用 root 运行。")
    }else notice(action==="check"||action==="clean"||action==="geo"?"维护完成":"已保存。节点通常在 20–40 秒内同步。")
    await refresh()
   }catch(e){notice(String(e))}finally{wait(false)}
 }
 const rows=(state?.rows||[]).filter(r=>(r.name+" "+r.group).toLowerCase().includes(query.toLowerCase()))
 return <details className="joan" onToggle={e=>{open(e.currentTarget.open);if(!e.currentTarget.open)command("")}}>
 <summary>节点管理 · 1.2.5-R7 <small>批量配置 / 月流量 / 一次性部署</small></summary>
 <div className="jcontent">
 <div className="jbar"><input aria-label="筛选节点" placeholder="搜索名称或分组" value={query} onChange={e=>search(e.target.value)}/>
 <button onClick={()=>select(rows.map(r=>r.id))}>全选结果</button><button onClick={()=>select([])}>清空选择</button><span>已选 {ids.length} 台</span><button onClick={refresh}>刷新</button></div>
 <div className="jrows">{rows.map(r=>{
  const a=r.actual,age=(state?.now||0)-a.Seen
  return <label key={r.id} className="jrow"><input type="checkbox" checked={ids.includes(r.id)} onChange={e=>select(e.target.checked?[...ids,r.id]:ids.filter(v=>v!==r.id))}/>
  <span><b>{r.name}</b> {r.group} · {a.Build||r.version||"未知版本"}<br/>
  {!a.Seen?"未收到 R7 配置回报":<>{age>90?"已 "+age+" 秒未收到心跳":"心跳正常"} · {a.Revision===r.desired?"已同步":"等待同步"} · {a.Day?"每月 "+a.Day+" 日":"未开启月统计"} · {a.Interval} 秒 · 上传 {traffic(a.Up)} / 下载 {traffic(a.Down)} GiB<br/>远程控制{a.SSHOff?"关":"开"} · 自动更新{a.UpdatesOff?"关":"开"} · 网卡 {a.Include||"默认"} / 排除 {a.Exclude||"无"} · 挂载 {a.Mounts||"默认"}{a.Problem&&<><br/>最近异常 {a.Problem}</>}</>}
  </span></label>})}</div>
 <div className="jbar">{["配置","流量","部署","维护"].map(v=><button key={v} aria-pressed={tab===v} onClick={()=>{switchTab(v);notice("");command("")}}>{v}</button>)}</div>
 {tab==="配置"&&<form onSubmit={e=>{
   e.preventDefault();const data=new FormData(e.currentTarget);const changes:Record<string,unknown>={}
   data.forEach((v,k)=>{if(v!=="")changes[k]=["Day","Interval"].includes(k)?Number(v):v==="-"?"":v})
   if(Object.keys(changes).length&&confirm("将更新选中的 "+ids.length+" 个节点，继续？"))void run("configure",changes)
 }}>
 <p>留空保留原值。网卡、挂载点和分组填 - 可清空。面板设置优先于本机配置。</p>
 <div className="jfields">
 <label>月重置日<input name="Day" type="number" min={0} max={31} placeholder="0 禁用，1–31"/></label>
 <label>采集间隔（秒）<input name="Interval" type="number" min={1} max={300} step={0.1}/></label>
 <label>仅统计网卡<input name="Include" placeholder="eth0,eth1"/></label>
 <label>排除网卡<input name="Exclude" placeholder="docker0"/></label>
 <label>挂载点<input name="Mounts" placeholder="/;/data"/></label>
 <label>分组<input name="Group" maxLength={100}/></label></div>
 <div className="jbar"><button disabled={!ids.length||busy}>保存设置</button><button type="button" disabled={!ids.length||busy} onClick={()=>{if(confirm("移除选中节点的面板配置和流量修正，恢复本机设置？"))void run("local")}}>恢复本机设置</button></div></form>}
 {tab==="流量"&&<form onSubmit={e=>{e.preventDefault();const data=new FormData(e.currentTarget);const Up=Math.round(Number(data.get("up"))*gib),Down=Math.round(Number(data.get("down"))*gib)
 if(confirm("将 "+ids.length+" 台节点的本周期流量分别设为上传 "+traffic(Up)+"、下载 "+traffic(Down)+" GiB？"))void run("adjust",{Up,Down,Confirm:"APPLY"})}}>
 <p>只修正本周期累计值，不删除历史曲线。下一周期自动恢复正常计数。</p><div className="jfields">
 <label>上传 GiB<input name="up" required type="number" step="any" min="0"/></label>
 <label>下载 GiB<input name="down" required type="number" step="any" min="0"/></label></div>
 <div className="jbar"><button disabled={!ids.length||busy}>设置已用流量</button>
 <button type="button" disabled={!ids.length||busy} onClick={()=>{if(confirm("确认清零所选 "+ids.length+" 台节点本周期上传及下载？"))void run("adjust",{Up:0,Down:0,Confirm:"APPLY"})}}>清零本周期</button></div></form>}
 {tab==="部署"&&<><p>选择一个节点。使用当前面板 HTTPS 地址和默认参数，签发新指令后旧指令失效。</p>
 <button disabled={ids.length!==1||busy} onClick={()=>location.protocol==="https:"?void run("ticket"):notice("请通过 HTTPS 登录后生成一次性部署指令")}>生成 Linux 一次性指令</button>
 {cmd&&<><textarea readOnly aria-label="一次性部署指令" value={cmd} onClick={e=>e.currentTarget.select()}/><button onClick={()=>navigator.clipboard.writeText(cmd).then(()=>notice("已复制")).catch(()=>notice("请手动复制"))}>复制</button></>}</>}
 {tab==="维护"&&<><p>SQLite 主文件 {state?.size? (state.size/1048576).toFixed(1)+" MiB":"暂无数据"}。清理前请备份，清理指标不会自动缩小数据库文件。</p>
 <div className="jbar"><button disabled={busy} onClick={()=>void run("check")}>检查 SQLite</button><button disabled={busy} onClick={()=>{const d=Number(prompt("保留最近多少天的主机和 GPU 指标？最少 7 天","90"));if(Number.isInteger(d)&&d>=7&&confirm("永久清除 "+d+" 天以前的监控指标？"))void run("clean",{Days:d,Confirm:"PURGE"})}}>清理历史指标</button>
 <button disabled={busy} onClick={()=>{if(confirm("从 Joan-bbs 最新发布下载并验证国家库？"))void run("geo")}}>更新本地国家库</button></div></>}
 <p role="status">{busy?"处理中…":msg}</p>
 </div></details>
}
