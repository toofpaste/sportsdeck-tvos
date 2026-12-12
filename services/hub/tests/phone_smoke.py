import tempfile,subprocess,os,time,sys,pathlib,re
from playwright.sync_api import sync_playwright
with tempfile.TemporaryDirectory() as d:
 p=subprocess.Popen(['.venv/bin/python','hub.py','--data',d,'--port','18765'],stdout=subprocess.PIPE,text=True)
 try:
  p.stdout.readline();code=p.stdout.readline().strip().split()[-1]
  with sync_playwright() as pw:
   b=pw.chromium.launch(executable_path='/usr/bin/chromium',headless=True)
   page=b.new_page(viewport={'width':390,'height':844})
   page.set_default_timeout(5000)
   page.on('pageerror',lambda e:print('page error',str(e)))
   page.goto('http://127.0.0.1:18765')
   page.fill('input[name=code]',code);page.click('#auth button')
   page.click('#add');page.select_option('select[name=kind]','direct')
   page.fill('input[name=name]','North Coast Sports');page.fill('input[name=url]','https://example.invalid/sample.m3u8')
   page.get_by_text('Save source',exact=True).click();page.wait_for_selector('#cards h2')
   page.wait_for_selector('#toast',state='hidden',timeout=8000)
   assert page.evaluate('document.documentElement.scrollWidth')==390
   page.screenshot(path=d+'/mobile.png',full_page=True)
   page.click('[data-tab=devices]');page.click('#tv');page.wait_for_selector('#code:not(:empty)')
   assert page.locator('#qr').evaluate('(img)=>img.naturalWidth')>0
   page.click('[data-tab=library]');page.fill('input[name=favorites]','Portland');page.click('#prefs button')
   page.wait_for_timeout(400);page.reload();page.click('[data-tab=library]');assert page.input_value('input[name=favorites]')=='Portland'
   page.click('[data-tab=sources]');page.click('#cards .sub:nth-last-child(2)')
   page.get_by_text('Enable',exact=True).wait_for()
   print('Phone pairing, import, QR, preferences and disable passed')
   b.close()
 finally:p.terminate();p.wait()
