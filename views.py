from flask import render_template, request, Blueprint, redirect
import os
import string
import random
import datetime
from PIL import Image

spentMoney = 333
calculatingFrom = '2024-08-10 19:00:12'
year = 2024
month = 8
day = 10
hour = 19
minute = 9
second = 12
hours = ((((((year * 12) + month) * 30) + day) * 24) + hour) + (((second / 60) + minute) / 60.0)

views = Blueprint('views', __name__)
path = os.getcwd() + '/data/'
if not os.path.exists(path):
    os.makedirs(path)

def isDesktop():
    return not '/v/' in str(request.url)

def exists(folder, file=''):
    if len(folder) > 0: folder += '/'
    p = path + folder + file
    return os.path.exists(p)

def oslst(folder):
    if len(folder) > 0: folder += '/'
    p = path + folder
    if not os.path.exists(p): return []
    return os.listdir(p)

def read(folder, title, prefixIfExists='', suffixIfExists=''):
    if len(folder) > 0: folder += '/'
    p = path + folder + title
    if not os.path.exists(p): return ''
    content = ''
    f = open(p, 'r', encoding='utf8')
    lines = f.readlines()
    for line in lines: content += line
    f.close()
    if len(content) > 0:
        content = prefixIfExists + content + suffixIfExists
    return content

def save(folder, title, content):
    if len(content) <= 0:
        delete(folder + '/' + title)
        return
    if len(folder) > 0: folder += '/'
    p = path + folder
    if 'data/user/robot' in p: return
    if not os.path.exists(p):
        os.makedirs(p)
    f = open(p + title, 'w', encoding='utf8')
    f.write(content)
    f.close()
    return content

def saveAppend(folder, title, content):
    if len(content) <= 0: delete(folder, title)
    if len(folder) > 0: folder += '/'
    p = path + folder
    if not os.path.exists(p):
        os.makedirs(p)
    f = open(p + title, 'a', encoding='utf8')
    f.write(content)
    f.close()
    return content

def delete(folder):
    p = path + folder
    while os.path.exists(p):
        try:
            if os.path.exists(p):
                os.remove(p)
            break
        except Exception as e:
            lst = os.listdir(p)
            for l in lst:
                if os.path.isfile(p + '/' + l):
                    os.remove(p + '/' + l)
                else: delete(folder + '/' + l)
            if os.path.exists(p):
                os.removedirs(p)
    if os.path.exists(p):
        os.removedirs(p)

def makeId():
    count = 20
    chars = string.ascii_lowercase + string.digits
    id = ''
    while len(id) < count:
        id += chars[int(random.random() * len(chars))]
    return id

def getDataFromUrl(name):
    url = str(request.url)
    if not '?' in url: return ''
    a1 = url.split('?')[1].split('&')
    for a in a1:
        if a.startswith(name+'='): return a.replace(name+'=', '')
    return ''

def getDate():
    d = datetime.datetime.now()
    return f'{d.year}/{d.month}/{d.day} {d.hour}:{d.minute}:{d.second}'

##
##
##

@views.route('/', methods=["POST", "GET"])
@views.route('/v/', methods=["POST", "GET"])
def none():
    return render_template('index_v.html')