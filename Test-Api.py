import json, os, subprocess, tempfile, time, socket
from urllib.request import Request, urlopen
from urllib.error import HTTPError
from pathlib import Path
if not __debug__:
    raise RuntimeError('Run tests without -O')
os.chdir(Path(__file__).parent)
with socket.socket() as sock:
    sock.bind(('127.0.0.1',0))
    url='http://127.0.0.1:'+str(sock.getsockname()[1])
count=0
def call(path,body=None,token='',method=None,error=None):
    global count
    req=Request(url+'/api/'+path,None if body is None else json.dumps(body).encode(),
        {'Content-Type':'application/json','Authorization':'Bearer '+token},method=method)
    try:
        with urlopen(req,timeout=5) as res:
            data=json.loads(res.read() or 'null')
    except HTTPError as e:
        if e.code!=error: raise RuntimeError(path,e.code,e.read().decode())
        data=None
    else:
        if error: raise RuntimeError(path,'expected',error)
    count+=1
    return data
pw='DemoTest123!'
with tempfile.TemporaryDirectory() as tmp:
    server=subprocess.Popen(['dotnet','Api/bin/Debug/net11.0/MarketplaceApi.dll','--urls',url],
        env=dict(os.environ,Market__AdminPassword=pw,Market__Database=tmp+'/test.db'),
        stdout=subprocess.DEVNULL,creationflags=subprocess.CREATE_NO_WINDOW)
    try:
        for i in range(60):
            if server.poll()!=None: raise RuntimeError('API stopped')
            try: urlopen(url,timeout=.5).close();break
            except OSError: time.sleep(.1)
        # Шесть дополнительных запросов для таблицы 3 отчёта.
        cases = [
            ('categoryId=2&minPrice=190&maxPrice=300&sort=price', [(2, 190), (4, 300)]),
            ('minPrice=300&maxPrice=300', [(4, 300)]),
            ('minPrice=301&maxPrice=349', []),
            ('categoryId=2&sort=expensive', [(4, 300), (2, 190)]),
            ('inStock=true&sort=price', [(2, 190), (4, 300), (1, 350), (3, 650)]),
        ]
        for query, expected in cases:
            actual = [(item['id'], item['price']) for item in call('products?' + query)]
            assert actual == expected, (query, expected, actual)
        call('products?minPrice=301&maxPrice=300', error=400)
        assert len(call('products'))==4
        call('cart',error=401)
        creds=dict(login='tester',password=pw)
        call('auth/register',dict(**creds,passwordConfirmation='wrong'),error=400)
        call('auth/register',dict(**creds,passwordConfirmation=pw))
        user=call('auth/login',creds)['accessToken']
        admin=call('auth/login',dict(login='admin',password=pw))['accessToken']
        call('admin/orders',token=user,error=403)
        assert call('products?sort=price')[0]['id']==2
        assert call('products?sort=expensive')[0]['id']==3
        call('products?sort=bad',error=400)
        call('favorites/1',{},user,'PUT')
        call('favorites/1/move-to-cart',{},user)
        assert call('cart',token=user)['total']==350
        call('products/1/review',dict(rating=5,comment='Удобный калькулятор'),user,'PUT')
        assert call('products?sort=rating')[0]['rating']==5
        buy=dict(productId=4,quantity=2,method='Delivery',address='Москва, ул. Лесная, 1')
        call('orders',buy,user,error=400)
        call('orders',dict(buy,pickupId=1),user,error=400)
        assert not call('orders',token=user) and call('products/4')['stock']==25
        call('orders',dict(productId=4,quantity=2,method='Pickup',pickupId=1),user)
        prod=call('products/4')
        assert prod['stock']==23
        def update(**kw): call('admin/products/4',dict(prod,**kw),admin,'PUT')
        update(price=600.01)
        call('orders',dict(buy,quantity=1),user)
        history=call('orders?oldestFirst=true',token=user)
        assert [o['total'] for o in history]==[600,600.01]
        assert call('orders/1',token=user)['items'][0]['unitPrice']==300
        call('admin/orders/2/status',dict(status='Cancelled'),admin,'PATCH')
        assert call('products/4')['stock']==23 and call('orders/2',token=user)['status']=='Cancelled'
        for change in [dict(stock=0),dict(available=False)]:
            update(**change)
            assert len(call('products?inStock=true'))==3
            call('orders',buy,user,error=409)
        # Смена остатка и статуса не добавляет строк. Возврат прежней цены добавляет.
        def prices():
            return [x['price'] for x in call('products/4/prices')]
        assert prices() == [300, 600.01, 300]
        call('products/99999/prices', error=404)
        call('admin/products/4',dict(prod,price=111),user,'PUT',403)
        assert prices() == [300, 600.01, 300]
        update(price=250)
        update(price=250,stock=15)
        assert prices() == [250, 300, 600.01, 300]
        assert call('orders/1',token=user)['items'][0]['unitPrice']==300
        from urllib.parse import quote
        assert [x['id'] for x in call('products?search='+quote('РУЧЕК   набор'))] == [4]
        assert call('products?search='+quote('ручек лампа')) == []
        assert count == 50
        print(count,'HTTP checks OK')
    finally:
        server.terminate()
        server.wait()

