from pathlib import Path
import sys,re
root=Path(__file__).resolve().parents[1]
def revision(new):
 assert str(new).isdigit() and int(new)>=5
 for name in ['build/console/Console.tsx','build/console/agent.go','build/series.py','bootstrap.sh','README.md','docs/guide.md','docs/about.md','install.sh','install-agent.sh','install.ps1','package.sh','tests/deploy.sh','tests/templates.mjs','build/deploy.ts','build/compile.sh','build/update.go','.gitignore']:
  p=root/name
  s=p.read_text()
  s=re.sub(r'(?<=-r)\d+\b',str(new),s)
  s=re.sub(r'\bR[4-9][0-9]*\b','R'+str(new),s)
  s=re.sub(r'const revision = \d+',f'const revision = {new}',s)
  p.write_text(s)
 (root/'VERSION').write_text(str(new)+'\n')
if __name__=='__main__':revision(sys.argv[1] if len(sys.argv)>1 else (root/'VERSION').read_text().strip())
