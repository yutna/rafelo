class PagesController
  def show
    render_page("sales/orders/index", props: {})
  end
end
