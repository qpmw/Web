from flask import Flask

application = Flask(__name__)
application.config['SECRET_KEY'] = 'sfdbgrhy45hjuyki'

from views import views
application.register_blueprint(views, url_prefix='/')

if __name__ == '__main__':
    application.run(debug=True)
