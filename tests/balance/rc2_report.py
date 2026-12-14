"""Aggregate unfiltered per-seed JSONL output from rc2_batch.gd. Python 3.10+."""
from pathlib import Path
from statistics import median,mean
from math import ceil
import csv,json,sys
D=Path(sys.argv[1])
def avg(xs):return round(mean(xs),2) if xs else ''
def q(xs,p=.5):return (median(xs) if p==.5 else sorted(xs)[ceil(len(xs)*p)-1]) if xs else ''
def pc(x,y):return f'{100*x/y:.1f}%' if y else '—'
def count(items):return sum(bool(x) for x in items)
def save(filename,table):
 with (D/filename).open('w',newline='',encoding='utf-8-sig') as f:csv.writer(f).writerows(table)
def md(header,rows):return '| '+' | '.join(header.split())+' |\n|'+'---|'*len(header.split())+'\n'+''.join('| '+' | '.join(map(str,r))+' |\n' for r in rows)
stage=[['build','strategy','stage','reached','wins','fail_rate','one_move','won_steps_mean','won_steps_median','all_steps_mean','remaining_mean','A_damage_p50','A_p90','B_damage_p50','B_p90','income_per_player','entry_gold','end_gold','units_per_visit','sold_out','can_afford_all','refresh_per_visit','base','route','spare','interest','gold_tile','net_other','item_subset','paid','refresh_paid','refund','max_hit','max_waves','all_steps_median']]
summary=[['build','strategy','runs','wins','end_gold','income','purchases','can_afford_all','sold_out','refreshes','formed_sides','median_formation','late_hit','late_chain','late_one_move','cap_events','gold_income','refresh_paid','refund','paid','stages','late_stages','first_shop_gold_at_least_7']]
chapter=[['build','strategy','chapter','reached','cleared','conditional','cumulative']]
first=[['build','strategy','seeds','both_killed','lower_p50','lower_p90','A_p50','B_p50','preferred_actual_sides','actual_p50','actual_p90']]
origin=[]
runs={}
for path in sorted(D.glob('*.jsonl')):
 b,t,n,stop=path.stem.split('-')
 rs=list(map(json.loads,path.read_text(encoding='utf8').splitlines()))
 assert [r['seed'] for r in rs]==list(range(6401,6401+int(n)))
 ss=[s for r in rs for s in r['stages']]
 if stop=='1':
  xs=[min(s['first']) for s in ss]
  hits=[r['stages'][0]['first'][i] for r in rs for i,id in enumerate(r['opening']) if t=='starter_'+id]
  first.append([b,t,len(rs),count(s['won'] for s in ss),q(xs),q(xs,.9),q([s['first'][0] for s in ss]),q([s['first'][1] for s in ss]),len(hits),q(hits),q(hits,.9)])
  continue
 for r in rs:
  assert sum(r['end'])-sum(r['start'])==sum(s['income']+s['refund']-s['paid']-s['refresh_cost'] for s in r['stages']), (path,r['seed'])
 def totals(key,rows=ss):return sum(s[key] for s in rows)
 def visits(rows):return [s for s in rows if s['shop']]
 def late(key,rows):return max((max(s[key]) if isinstance(s[key],list) else s[key] for s in rows),default='—')
 def once(s):return s['won'] and s['steps_used']==1
 for i in range(1,int(stop)+1):
  sub=[s for s in ss if s['stage']==i]
  if not sub:continue
  wins=[s['steps_used'] for s in sub if s['won']]
  allsteps=[s['steps_used'] for s in sub]
  v=visits(sub)
  nv=2*len(v)
  stage.append([b,t,i,len(sub),len(wins),pc(len(sub)-len(wins),len(sub)),pc(count(map(once,sub)),len(sub)),avg(wins),q(wins),avg(allsteps),avg([s['steps_left'] for s in sub]),*[q([s['damage'][j] for s in sub],z) for j in [0,1] for z in [.5,.9]],avg([s['income']/2 for s in sub]),avg([sum(s['left_gold'])/2 for s in v]),avg([s['end']/2 for s in sub]),avg([s['bought']/2 for s in v]),pc(totals('empty',v),nv),pc(totals('afford',v),nv),avg([s['refreshes']/2 for s in v]),*[avg([s[k]/2 for s in sub]) for k in ['base','route','steps','interest','tile_gold','relic_gold','item_gold','paid','refresh_cost','refund']],late('max_hit',sub),late('max_waves',sub),q(allsteps)])
 for c in range(1,int(stop)//4+1):
  started=count(s['stage']==4*c-3 for s in ss)
  won=count(s['stage']==4*c and s['won'] for s in ss)
  chapter.append([b,t,c,started,won,pc(won,started),pc(won,len(rs))])
 forms=[a['stage'] for r in rs for a in r['formation'] if a]
 v=visits(ss)
 nv=2*len(v)
 back=[s for s in ss if s['stage']>=13]
 summary.append([b,t,len(rs),count(r['won'] for r in rs),avg([sum(r['end'])/2 for r in rs]),avg([s['income']/2 for s in ss]),avg([s['bought']/2 for s in v]),pc(totals('afford'),nv),pc(totals('empty'),nv),avg([s['refreshes']/2 for s in v]),len(forms),q(forms) or '—',late('max_hit',back),late('max_waves',back),pc(count(map(once,back)),len(back)),totals('cap',rs),avg([s['tile_gold']/2 for s in ss]),avg([s['refresh_cost']/2 for s in ss]),avg([s['refund']/2 for s in ss]),avg([s['paid']/2 for s in ss]),len(ss),len(back),pc(count(g>=7 for s in v if s['stage']==1 for g in s['left_gold']),2*count(s['stage']==1 for s in v))])
 runs[b,t]=rs
 total=totals('income')
 origin.append([b,t,total,*[pc(totals(k),total) for k in ['base','route','steps','interest','tile_gold','relic_gold','item_gold']],totals('paid'),totals('refresh_cost'),totals('refund')])
for name,table in zip(['stage','summary','chapter','first','sources'],[stage,summary,chapter,first,[['build','strategy','total','base','route','spare','interest','gold_tile','net_other','item_subset','paid','refresh_cost','refund']]+origin]):save(name+'.csv',table)
def paired(t='basic'):
 return [[s for s in stage if s[0]==b and s[1]==t] for b in ['rc1','lean']]
a,z=paired()
hp=lambda b,i:next(s['hp'][0] for r in runs[b,'basic'] for s in r['stages'] if s['stage']==i)
table=md('关 HP旧→新 旧均/中 新均/中 新到达 旧一步 新一步 新失败 新余步 旧收入 新收入 新入店',[[j[2],str(hp('rc1',j[2]))+'→'+str(hp('lean',j[2])),f'{i[7]}/{i[8]}',f'{j[7]}/{j[8]}',j[3],i[6],j[6],j[5],j[10],i[15],j[15],j[16] or '—'] for i,j in zip(a,z)])
parts=[
md('优先选择 旧双杀/96 新双杀/96 较低侧P50 较低侧P90 实际首选侧数 首选侧P50 首选侧P90',[[r[1],r[3],next((x[3] for x in first if x[0]=='lean' and x[1]==r[1]),'—'),*r[4:6],*r[8:]] for r in first if r[0]=='rc1']),
md('资源 策略 通关/24 人均余额 每关收入 可买空 购买件数',[[r[0],r[1],r[3],r[4],r[5],r[7],r[6]] for r in summary if r[1] in ['basic','private','economy'] and r[0] not in ['soft','firm']]),
table,
md('资源 策略 第一章 第二章 第三章 第四章 第五章 第六章',[[b,t]+[f'{r[4]}/{r[3]}' if r[3] else '—' for r in chapter if r[:2]==[b,t]] for b in ['rc1','lean'] for t in ['basic','private','immediate','random','directed','economy','burst']]),
md('资源 策略 通关 余额 购买 可买空 买空 刷新 成型侧 中位关 后段峰值 波数 后段一步 触顶',[[r[0],r[1],r[3],r[4],*r[6:16]] for r in summary if r[0] in ['rc1','lean']]),
md('资源 策略 总收入 基础 路线 余步 利息 黄金 其他净额 道具子集 采购 刷新 回款',[r for r in origin if r[0] in ['rc1','lean'] and r[1] in ['basic','economy','gold_mix','power_mix','saving','directed','clear']])]
(D/'tables.md').write_text('\n\n'.join(parts),encoding='utf8')
print(len(stage)-1,'stage records',len(summary)-1,'batches')